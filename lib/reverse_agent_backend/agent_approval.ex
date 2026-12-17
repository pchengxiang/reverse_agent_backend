defmodule ReverseAgentBackend.AgentApproval do
  @moduledoc "Local, out-of-band confirmation for granting Agent filesystem access."

  def confirm(text) do
    case :os.type() do
      {:win32, _} -> windows_confirm(text)
      _ -> {:error, "此系統不支援 Windows 授權視窗。"}
    end
  end

  defp windows_confirm(text) when byte_size(text) <= 8_000 do
    executable =
      Path.join([
        System.get_env("SystemRoot") || "C:/Windows",
        "System32",
        "WindowsPowerShell",
        "v1.0",
        "powershell.exe"
      ])

    script = """
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    Add-Type -AssemblyName System.Windows.Forms
    $result = [System.Windows.Forms.MessageBox]::Show(
      $env:REVERSE_AGENT_APPROVAL_TEXT, 'ReverseAgentPlatform - Agent 權限',
      [System.Windows.Forms.MessageBoxButtons]::YesNo,
      [System.Windows.Forms.MessageBoxIcon]::Warning,
      [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
    if ($result -eq [System.Windows.Forms.DialogResult]::Yes) {
      [Console]::Write($env:REVERSE_AGENT_APPROVAL_TOKEN)
    }
    """

    encoded = script |> :unicode.characters_to_binary(:utf8, {:utf16, :little}) |> Base.encode64()
    token = Base.encode16(:crypto.strong_rand_bytes(32))

    port =
      Port.open({:spawn_executable, executable}, [
        :hide,
        :binary,
        :exit_status,
        :stderr_to_stdout,
        :use_stdio,
        {:env,
         [
           {~c"REVERSE_AGENT_APPROVAL_TEXT", String.to_charlist(text)},
           {~c"REVERSE_AGENT_APPROVAL_TOKEN", String.to_charlist(token)}
         ]},
        {:args, ["-NoProfile", "-NonInteractive", "-STA", "-EncodedCommand", encoded]}
      ])

    await(port, "", token, System.monotonic_time(:millisecond) + 120_000)
  rescue
    _ -> {:error, "無法啟動 Windows 授權視窗。"}
  end

  defp windows_confirm(_), do: {:error, "授權清單過長，請分批加入工作桌。"}

  defp await(port, output, token, deadline) do
    receive do
      {^port, {:data, data}} ->
        await(port, output <> data, token, deadline)

      {^port, {:exit_status, 0}} ->
        if :binary.match(output, token) != :nomatch, do: :approved, else: :declined

      {^port, {:exit_status, _}} ->
        {:error, "Windows 授權視窗執行失敗。"}
    after
      max(deadline - System.monotonic_time(:millisecond), 0) ->
        if Port.info(port), do: Port.close(port)
        {:error, "授權逾時，請重新操作。"}
    end
  end
end
