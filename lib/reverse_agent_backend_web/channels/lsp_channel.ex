defmodule ReverseAgentBackendWeb.LspChannel do
  @moduledoc """
  Phoenix channel that bridges the front‑end (WebSocket) with the
  `ReverseAgentBackend.LSP.LspServer` process.
  """

  use Phoenix.Channel

  # -------------------------------------------------------------------------
  # 依賴 LspServer 進行實際的 LSP 請求轉發
  # -------------------------------------------------------------------------
  alias ReverseAgentBackend.LSP.LspServer

  # -------------------------------------------------------------------------
  # Channel lifecycle
  # -------------------------------------------------------------------------
  @impl true
  def join("lsp:session", _payload, socket) do
    # 訂閱 LspServer 廣播的 LSP 回應
    Phoenix.PubSub.subscribe(ReverseAgentBackend.PubSub, "lsp:responses")
    {:ok, socket}
  end

  # -------------------------------------------------------------------------
  # 收到前端發出的 LSP 請求
  # -------------------------------------------------------------------------
  @impl true
  def handle_in("lsp:request", %{} = payload, socket) do
    # 前端送來的 map → JSON string
    json = Jason.encode!(payload)

    # 交給 LspServer 處理
    LspServer.send(json)

    {:noreply, socket}
  end

  # -------------------------------------------------------------------------
  # 收到 LspServer (PubSub) 廣播的 LSP 回應
  # -------------------------------------------------------------------------
  @impl true
  def handle_info({:lsp_message, message}, socket) do
    # 把 JSON 輸出給前端
    push(socket, "lsp:response", Jason.decode!(message))
    {:noreply, socket}
  end
end
