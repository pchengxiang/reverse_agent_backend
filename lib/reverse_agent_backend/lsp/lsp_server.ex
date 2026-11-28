defmodule ReverseAgentBackend.LSP.LspServer do
  @moduledoc """
  GenServer that owns a single ElixirLS process (stdio mode) and forwards
  JSON‑RPC messages between Phoenix channels and the language server.
  """

  use GenServer
  require Logger

  # -------------------------------------------------------------------------
  # Path to the ElixirLS binary – this **must** stay here (LspServer owns it)
  # -------------------------------------------------------------------------
  @elixir_ls_path Path.join([
    Path.expand("../..", __DIR__),   # 兩層回到專案根目錄
    "elixir_ls",
    case :os.type() do
      {:win32, _} -> "language_server.bat"
      _ -> "language_server.sh"
    end
  ])

  # -------------------------------------------------------------------------
  # Public API
  # -------------------------------------------------------------------------
  @spec start_link(term()) :: GenServer.on_start()
  def start_link(_init_arg) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  @doc """
  Send a JSON‑encoded LSP request to the language server.
  """
  @spec send(String.t()) :: :ok
  def send(json) when is_binary(json) do
    GenServer.cast(__MODULE__, {:send, json})
  end

  # -------------------------------------------------------------------------
  # GenServer callbacks
  # -------------------------------------------------------------------------
  @impl true
  @spec init(map()) :: {:ok, %{port: port(), buffer: String.t()}}
  def init(_args) do
    port = start_elixir_ls()
    {:ok, %{port: port, buffer: ""}}
  end

  @impl true
  @spec handle_cast({:send, String.t()}, map()) :: {:noreply, map()}
  def handle_cast({:send, json}, %{port: port} = state) do
    framed = "Content-Length: #{byte_size(json)}\r\n\r\n" <> json
    Port.command(port, framed)
    {:noreply, state}
  end

  @impl true
  @spec handle_info({port(), {:data, binary()}}, map()) :: {:noreply, map()}
  def handle_info({port, {:data, data}}, %{port: port, buffer: buf} = state) do
    buffer = buf <> data
    {messages, rest} = extract_lsp_messages(buffer)

    Enum.each(messages, fn msg ->
      maybe_broadcast(msg)
    end)

    {:noreply, %{state | buffer: rest}}
  end

  @impl true
  @spec handle_info({port(), {:exit_status, non_neg_integer()}}, map()) :: {:noreply, map()}
  def handle_info({port, {:exit_status, code}}, %{port: port} = state) do
    Logger.warning("[LspServer] ElixirLS exited (status #{code}), restarting…")
    new_port = start_elixir_ls()
    {:noreply, %{state | port: new_port, buffer: ""}}
  end

  # -------------------------------------------------------------------------
  # Helper to broadcast only real LSP messages (ignore logMessage & telemetry)
  # -------------------------------------------------------------------------
  defp maybe_broadcast(msg) do
    case Jason.decode(msg) do
      {:ok, %{"method" => "window/logMessage"}} ->
        Logger.debug("[LspServer] logMessage ignored")
      {:ok, %{"method" => "telemetry/event"}} ->
        Logger.debug("[LspServer] telemetry ignored")
      {:ok, _decoded} ->
        Phoenix.PubSub.broadcast(
          ReverseAgentBackend.PubSub,
          "lsp:responses",
          {:lsp_message, msg}
        )
      error ->
        Logger.error("[LspServer] JSON decode error: #{inspect(error)}")
    end
  end

  # -------------------------------------------------------------------------
  # Helper: spawn the LS binary
  # -------------------------------------------------------------------------
  @spec start_elixir_ls() :: port()
  defp start_elixir_ls do
    unless File.exists?(@elixir_ls_path) do
      raise "ElixirLS binary not found at #{@elixir_ls_path}"
    end

    Logger.info("[LspServer] spawning ElixirLS: #{@elixir_ls_path}")

    # Windows: no :packet option (not supported for spawn_executable)
    Port.open(
      {:spawn_executable, @elixir_ls_path},
      [:binary, :exit_status, :use_stdio]
    )
  end

  # -------------------------------------------------------------------------
  # LSP framing parser – extract complete messages from a raw buffer
  # -------------------------------------------------------------------------
  @spec extract_lsp_messages(String.t()) :: {[String.t()], String.t()}
  defp extract_lsp_messages(buffer) do
    case parse_next_message(buffer) do
      {:ok, msg, rest} ->
        {more, final_rest} = extract_lsp_messages(rest)
        {[msg | more], final_rest}
      :incomplete ->
        {[], buffer}
    end
  end

  @spec parse_next_message(String.t()) :: {:ok, String.t(), String.t()} | :incomplete
  defp parse_next_message(<<"Content-Length:", _::binary>> = buffer) do
    case String.split(buffer, "\r\n\r\n", parts: 2) do
      [headers, body_and_rest] ->
        with [_, len_str] <- Regex.run(~r/Content-Length:\s*(\d+)/i, headers),
             {len, _} <- Integer.parse(len_str),
             true <- byte_size(body_and_rest) >= len do
          <<body::binary-size(^len), remaining::binary>> = body_and_rest
          {:ok, body, remaining}
        else
          _ -> :incomplete
        end

      _ ->
        :incomplete
    end
  end

  defp parse_next_message(buffer) do
    # Discard any non-LSP stdout output before the next Content-Length header
    case :binary.match(buffer, "Content-Length:") do
      {pos, _} ->
        <<_discarded::binary-size(^pos), rest::binary>> = buffer
        parse_next_message(rest)

      :nomatch ->
        :incomplete
    end
  end
end
