defmodule ReverseAgentBackendWeb.TerminalChannelTest do
  use ExUnit.Case, async: false
  import Phoenix.ChannelTest

  @endpoint ReverseAgentBackendWeb.Endpoint

  test "joins and returns PowerShell output" do
    if System.find_executable("powershell.exe") || System.find_executable("pwsh") do
      socket = socket(ReverseAgentBackendWeb.TerminalSocket, "test", %{})
      {:ok, _, channel} = subscribe_and_join(socket, "terminal:local", %{})
      assert_push "message", %{type: "ready"}, 2_000
      push(channel, "message", %{"type" => "command", "command" => "Write-Output '通道測試'"})
      assert_push "message", %{type: "busy", running: true}, 5_000
      assert_push "message", %{type: "output", data: output}, 10_000
      assert output =~ "通道測試"
      assert_push "message", %{type: "exit", code: 0}, 10_000
      assert_push "message", %{type: "busy", running: false}, 2_000
    end
  end
end
