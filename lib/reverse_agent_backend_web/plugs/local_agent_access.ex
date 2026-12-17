defmodule ReverseAgentBackendWeb.LocalAgentAccess do
  import Plug.Conn

  def init(opts), do: opts

  def call(conn, _) do
    local_ip = conn.remote_ip in [{127, 0, 0, 1}, {0, 0, 0, 0, 0, 0, 0, 1}]
    local_host = conn.host in ["localhost", "127.0.0.1", "::1"]

    origin_ok =
      case get_req_header(conn, "origin") do
        [] ->
          conn.method in ["GET", "HEAD"]

        [origin] ->
          uri = URI.parse(origin)
          uri.scheme in ["http", "https"] and uri.host in ["localhost", "127.0.0.1", "::1"]

        _ ->
          false
      end

    if local_ip and local_host and origin_ok do
      conn
    else
      conn |> send_resp(403, "Local access required") |> halt()
    end
  end
end
