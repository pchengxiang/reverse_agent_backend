# lib/reverse_agent_backend_web/channels/user_socket.ex
defmodule ReverseAgentBackendWeb.UserSocket do
  use Phoenix.Socket

  channel "lsp:*", ReverseAgentBackendWeb.LspChannel

  @impl true
  def connect(_params, socket, _connect_info) do
    {:ok, socket}
  end

  @impl true
  def id(_socket), do: nil
end
