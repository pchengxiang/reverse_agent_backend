defmodule ReverseAgentBackendWeb.HealthController do
  use ReverseAgentBackendWeb, :controller

  def index(conn, _params) do
    json(conn, %{status: "ok"})
  end
end
