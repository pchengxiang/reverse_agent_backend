# lib/reverse_agent_backend/lsp/server_manager.ex
defmodule ReverseAgentBackend.LSP.ServerManager do
  use GenServer

  @elixir_ls_path "path/to/elixir-ls/language_server.sh"
  # Windows: "path/to/elixir-ls/language_server.bat"

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def init(_opts) do
    # 用 Port 開啟 ElixirLS，透過 stdin/stdout 通訊 (LSP 標準)
    port = Port.open(
      {:spawn_executable, @elixir_ls_path},
      [:binary, :exit_status, :use_stdio, {:packet, :line}]
    )
    {:ok, %{port: port, buffer: "", subscribers: %{}}}
  end

  # 前端送來的 LSP 請求 → 寫入 ElixirLS stdin
  def send_request(request_json) do
    GenServer.cast(__MODULE__, {:send, request_json})
  end

  def handle_cast({:send, json}, %{port: port} = state) do
    # LSP 協議：Content-Length header + \r\n\r\n + body
    content = json
    header = "Content-Length: #{byte_size(content)}\r\n\r\n"
    Port.command(port, header <> content)
    {:noreply, state}
  end

  # ElixirLS stdout 回傳 → 解析後廣播給訂閱者
  def handle_info({port, {:data, data}}, state) do
    # 解析 LSP 回應（需處理 Content-Length framing）
    {messages, new_buffer} = parse_lsp_messages(state.buffer <> data)

    for msg <- messages do
      Phoenix.PubSub.broadcast(
        ReverseAgentBackend.PubSub,
        "lsp:responses",
        {:lsp_message, msg}
      )
    end

    {:noreply, %{state | buffer: new_buffer}}
  end
end
