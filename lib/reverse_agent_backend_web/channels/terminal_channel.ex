defmodule ReverseAgentBackendWeb.TerminalChannel do
  use Phoenix.Channel

  @impl true
  def join("terminal:local", _, socket) do
    cwd = System.get_env("TERMINAL_CWD") || Path.dirname(File.cwd!())
    send(self(), :ready)
    {:ok, assign(socket, cwd: cwd, port: nil, pending: "", marker: nil)}
  end

  @impl true
  def handle_in("message", %{"type" => "command", "command" => command}, socket)
      when is_binary(command) and byte_size(command) <= 16_000 do
    cond do
      socket.assigns.port ->
        push(socket, "message", %{type: "error", message: "A command is already running."})
        {:noreply, socket}

      String.trim(command) in ["clear", "cls"] ->
        push(socket, "message", %{type: "clear"})
        {:noreply, socket}

      true ->
        start_command(socket, command)
    end
  end

  def handle_in("message", %{"type" => "input", "data" => data}, socket)
      when is_binary(data) and byte_size(data) <= 65_536 do
    if socket.assigns.port, do: Port.command(socket.assigns.port, data)
    {:noreply, socket}
  rescue
    ArgumentError -> {:noreply, socket}
  end

  def handle_in("message", %{"type" => "kill"}, socket) do
    stop_port(socket.assigns.port)
    {:noreply, socket}
  end

  def handle_in("message", _, socket), do: {:noreply, socket}

  defp start_command(socket, command) do
    marker = "__TERMINAL_" <> Base.encode16(:crypto.strong_rand_bytes(16)) <> "__"
    encoded = Base.encode64(command)

    # PowerShell reports its final directory for the next command.
    script = """
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
    [Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
    $ErrorActionPreference = 'Continue'
    $global:LASTEXITCODE = 0
    try {
      $source = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('#{encoded}'))
      Invoke-Expression $source
      $ok = $?
      $code = $LASTEXITCODE
      if (!$ok -and $code -eq 0) { $code = 1 }
    } catch {
      [Console]::Error.WriteLine($_.ToString())
      $code = 1
    } finally {
      $location = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes((Get-Location).Path))
      [Console]::WriteLine('#{marker}' + $location + ':' + $code)
    }
    """

    executable = System.find_executable("powershell.exe") || System.find_executable("pwsh")

    if executable do
      script64 = script |> :unicode.characters_to_binary(:utf8, {:utf16, :little}) |> Base.encode64()
      port = Port.open({:spawn_executable, executable}, [
        :hide, :binary, :exit_status, :stderr_to_stdout, :use_stdio,
        {:cd, String.to_charlist(socket.assigns.cwd)},
        {:args, ["-NoLogo", "-NoProfile", "-NonInteractive", "-EncodedCommand", script64]}
      ])
      push(socket, "message", %{type: "busy", running: true})
      {:noreply, assign(socket, port: port, marker: marker, pending: "")}
    else
      push(socket, "message", %{type: "error", message: "PowerShell executable not found."})
      {:noreply, socket}
    end
  rescue
    error ->
      push(socket, "message", %{type: "error", message: Exception.message(error)})
      {:noreply, socket}
  end

  @impl true
  def handle_info(:ready, socket) do
    push(socket, "message", %{type: "ready", cwd: socket.assigns.cwd, shell: "PowerShell"})
    {:noreply, socket}
  end

  def handle_info({port, {:data, data}}, %{assigns: %{port: port}} = socket) do
    buffer = socket.assigns.pending <> data
    marker = socket.assigns.marker
    count = case :binary.match(buffer, marker) do
      {index, _} -> index
      :nomatch -> max(byte_size(buffer) - byte_size(marker) - 4, 0)
    end
    <<output::binary-size(^count), pending::binary>> = buffer
    {valid, rest} = valid_utf8(output)
    if valid != "", do: push(socket, "message", %{type: "output", stream: "stdout", data: valid})
    {:noreply, assign(socket, :pending, rest <> pending)}
  end

  def handle_info({port, {:exit_status, status}}, %{assigns: %{port: port}} = socket) do
    {cwd, code, output} =
      case :binary.split(socket.assigns.pending, socket.assigns.marker) do
        [before, metadata] ->
          with [location, code] <- String.split(String.trim(metadata), ":", parts: 2),
               {:ok, path} <- Base.decode64(location),
               {number, ""} <- Integer.parse(code) do
            {path, number, before}
          else
            _ -> {socket.assigns.cwd, status, socket.assigns.pending}
          end
        _ -> {socket.assigns.cwd, status, socket.assigns.pending}
      end

    {valid, _} = valid_utf8(output)
    if valid != "", do: push(socket, "message", %{type: "output", stream: "stdout", data: valid})
    push(socket, "message", %{type: "cwd", cwd: cwd})
    push(socket, "message", %{type: "exit", code: code})
    push(socket, "message", %{type: "busy", running: false})
    {:noreply, assign(socket, cwd: cwd, port: nil, pending: "", marker: nil)}
  end

  def handle_info(_, socket), do: {:noreply, socket}

  defp valid_utf8(data) do
    case :unicode.characters_to_binary(data, :utf8, :utf8) do
      binary when is_binary(binary) -> {binary, ""}
      {:incomplete, valid, rest} -> {valid, IO.iodata_to_binary(rest)}
      {:error, valid, rest} ->
        <<_, tail::binary>> = IO.iodata_to_binary(rest)
        {next, pending} = valid_utf8(tail)
        {valid <> "�" <> next, pending}
    end
  end

  defp stop_port(nil), do: :ok
  defp stop_port(port) do
    case Port.info(port, :os_pid) do
      {:os_pid, pid} ->
        if match?({:win32, _}, :os.type()) do
          System.cmd("taskkill", ["/PID", to_string(pid), "/T", "/F"], stderr_to_stdout: true)
        end
      _ -> :ok
    end
    if Port.info(port), do: Port.close(port)
  rescue
    _ -> :ok
  end

  @impl true
  def terminate(_, socket), do: stop_port(socket.assigns.port)
end
