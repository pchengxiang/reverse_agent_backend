defmodule ReverseAgentBackendWeb.FrontendController do
  use ReverseAgentBackendWeb, :controller

  def index(conn, _params) do
    path = Application.app_dir(:reverse_agent_backend, "priv/static/index.html")

    if File.regular?(path) do
      conn
      |> put_resp_content_type("text/html")
      |> send_file(200, path)
    else
      send_resp(conn, 503, "Frontend 尚未建置，請先執行 npm run build。")
    end
  end
end
