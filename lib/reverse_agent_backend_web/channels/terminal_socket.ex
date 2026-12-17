defmodule ReverseAgentBackendWeb.TerminalSocket do
  use Phoenix.Socket

  channel "terminal:local", ReverseAgentBackendWeb.TerminalChannel

  @impl true
  def connect(_, socket, %{peer_data: %{address: address}})
      when address == {127, 0, 0, 1} or address == {0, 0, 0, 0, 0, 0, 0, 1},
      do: {:ok, socket}

  def connect(_, _, _), do: :error

  @impl true
  def id(_), do: nil
end
