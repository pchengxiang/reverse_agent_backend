defmodule ReverseAgentBackend.AgentFiles do
  @moduledoc """
  Owns workspace grants and serializes Agent file operations with grant changes.
  Paths containing links are rejected, including links in the workspace root.
  """
  use GenServer

  def start_link(_), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  @impl true
  def init(state), do: {:ok, state}

  def request(session, operation, params \\ %{}) do
    GenServer.call(__MODULE__, {session, operation, params}, 180_000)
  end

  @impl true
  def handle_call({session, :close, _}, _, state) do
    {:reply, {:ok, %{}}, Map.delete(state, session)}
  end

  def handle_call({session, :open, %{"root" => root}}, _, state) do
    state = Map.delete(state, session)

    result =
      with {:ok, root} <- validate_root(root),
           :ok <- approve("允許 Agent 讀取此專案？\n" <> root),
           do: {:ok, %{root: root, desk: MapSet.new()}}

    case result do
      {:ok, workspace} -> {:reply, {:ok, %{}}, Map.put(state, session, workspace)}
      error -> {:reply, error, state}
    end
  end

  def handle_call({session, op, params}, _, state) do
    case Map.fetch(state, session) do
      :error ->
        {:reply, {:error, "尚未授權專案。"}, state}

      {:ok, workspace} ->
        case operate(workspace, op, params) do
          {:update, updated} -> {:reply, {:ok, %{}}, Map.put(state, session, updated)}
          result -> {:reply, result, state}
        end
    end
  end

  defp operate(ws, :desk, %{"clear" => true}), do: {:update, %{ws | desk: MapSet.new()}}

  defp operate(ws, :desk, %{"paths" => paths, "grant" => true})
       when is_list(paths) and length(paths) <= 100 do
    with {:ok, relatives} <- validate_grants(ws.root, paths),
         :ok <- approve("專案：" <> ws.root <> "\n允許 Agent 修改下列檔案？\n" <> Enum.join(relatives, "\n")) do
      {:update, %{ws | desk: MapSet.union(ws.desk, MapSet.new(relatives))}}
    end
  end

  defp operate(ws, :desk, %{"path" => path, "grant" => false}) do
    with {:ok, relative} <- relative_path(path) do
      {:update, %{ws | desk: MapSet.delete(ws.desk, relative)}}
    end
  end

  defp operate(ws, :desk, %{"path" => path, "grant" => true}) do
    with {:ok, relative} <- relative_path(path),
         {:ok, _} <- checked_file(ws.root, relative),
         :ok <- approve("允許 Agent 修改此檔案？\n" <> Path.join(ws.root, relative)) do
      {:update, %{ws | desk: MapSet.put(ws.desk, relative)}}
    end
  end

  defp operate(ws, :list_desk, _), do: {:ok, %{files: Enum.sort(ws.desk)}}

  defp operate(ws, :list, _) do
    with :ok <- check_directory(ws.root),
         {:ok, files, _} <- walk(ws.root, "", [], 0) do
      {:ok, %{files: Enum.reverse(files)}}
    end
  end

  defp operate(ws, :read, %{"path" => path}) do
    with {:ok, relative} <- relative_path(path),
         {:ok, full} <- checked_file(ws.root, relative),
         {:ok, data} <- File.read(full),
         true <- String.valid?(data) and byte_size(data) <= 480_000 do
      {:ok, %{path: relative, content: data, onDesk: MapSet.member?(ws.desk, relative)}}
    else
      false -> {:error, "檔案過大或不是 UTF-8 文字。"}
      {:error, reason} -> {:error, message(reason)}
    end
  end

  defp operate(ws, :write, %{"path" => path, "content" => content} = params)
       when is_binary(content) and byte_size(content) <= 480_000 do
    reason = Map.get(params, "reason", "修改檔案")

    with {:ok, relative} <- relative_path(path),
         true <- MapSet.member?(ws.desk, relative),
         {:ok, full} <- checked_file(ws.root, relative),
         :ok <- write_existing(full, content) do
      {:ok, %{path: relative, savedToDisk: true}}
    else
      false ->
        {:error,
         %{
           message: "需要使用者明確授權；未寫入。",
           path: path,
           reason: if(is_binary(reason), do: String.slice(reason, 0, 500), else: "修改檔案"),
           requiresAuthorization: true
         }}

      {:error, reason} ->
        {:error, message(reason)}
    end
  end

  defp operate(_, _, _), do: {:error, "不支援的操作。"}

  defp validate_grants(root, paths) do
    Enum.reduce_while(paths, {:ok, []}, fn path, {:ok, acc} ->
      with {:ok, relative} <- relative_path(path),
           {:ok, _} <- checked_file(root, relative) do
        {:cont, {:ok, [relative | acc]}}
      else
        error -> {:halt, error}
      end
    end)
  end

  defp approve(text) do
    approval =
      Application.get_env(
        :reverse_agent_backend,
        :agent_approval,
        ReverseAgentBackend.AgentApproval
      )

    case approval.confirm(text) do
      value when value in [true, :approved] -> :ok
      value when value in [false, :declined] -> {:error, "使用者未授權。"}
      {:error, reason} -> {:error, reason}
    end
  end

  defp write_existing(path, content) do
    # No create flag. Recheck after opening and before truncating.
    with {:ok, io} <- :file.open(String.to_charlist(path), [:read, :write, :binary, :raw]) do
      try do
        with {:ok, _} <- checked_regular(path),
             {:ok, 0} <- :file.position(io, 0),
             :ok <- :file.truncate(io),
             :ok <- :file.write(io, content) do
          :ok
        end
      after
        :file.close(io)
      end
    end
  end

  defp validate_root(root) when is_binary(root) do
    if Path.type(root) == :absolute and not String.starts_with?(root, ["\\\\", "//"]) do
      expanded = Path.expand(root)
      with :ok <- check_directory(expanded), do: {:ok, expanded}
    else
      {:error, "請提供本機絕對路徑。"}
    end
  end

  defp validate_root(_), do: {:error, "無效的專案路徑。"}

  defp relative_path(path) when is_binary(path) do
    normalized = String.replace(path, "\\", "/")
    parts = String.split(normalized, "/", trim: false)

    invalid =
      byte_size(normalized) > 2048 or
        Enum.any?(parts, fn part ->
          part in ["", ".", ".."] or String.ends_with?(part, [".", " "]) or
            Regex.match?(~r/[\x00-\x1f\x7f]/, part) or
            String.contains?(part, [":", <<0>>]) or
            Regex.match?(~r/^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)/i, part)
        end)

    if invalid, do: {:error, "無效的相對路徑。"}, else: {:ok, normalized}
  end

  defp relative_path(_), do: {:error, "無效的相對路徑。"}

  # Check every ancestor, including the root, without following links.
  defp check_directory(path) do
    [first | rest] = Path.split(path)

    Enum.reduce_while([first | rest], nil, fn part, parent ->
      current = if parent, do: Path.join(parent, part), else: part

      case File.lstat(current) do
        {:ok, %File.Stat{type: :directory}} -> {:cont, current}
        _ -> {:halt, :denied}
      end
    end)
    |> case do
      :denied -> {:error, "目錄不存在或含有連結，已拒絕存取。"}
      _ -> :ok
    end
  end

  defp checked_file(root, relative) do
    full = Path.join(root, relative)

    with :ok <- check_directory(Path.dirname(full)),
         {:ok, stat} <- checked_regular(full),
         true <- stat.size <= 480_000 do
      {:ok, full}
    else
      false -> {:error, "檔案過大。"}
      error -> error
    end
  end

  defp checked_regular(path) do
    case File.lstat(path) do
      {:ok, %File.Stat{type: :regular, links: links} = stat} when links <= 1 -> {:ok, stat}
      _ -> {:error, "檔案不存在、不是一般檔案或含有連結。"}
    end
  end

  defp walk(_, _, _, count) when count >= 20_000, do: {:error, "專案檔案數超過列出上限。"}

  defp walk(root, relative, acc, count) do
    dir = if relative == "", do: root, else: Path.join(root, relative)

    with :ok <- check_directory(dir), {:ok, names} <- File.ls(dir) do
      Enum.reduce_while(names, {:ok, acc, count}, fn name, {:ok, files, n} ->
        path = if relative == "", do: name, else: relative <> "/" <> name
        full = Path.join(root, path)

        result =
          with {:ok, _} <- relative_path(path) do
            case File.lstat(full) do
              {:ok, %File.Stat{type: :directory}} ->
                walk(root, path, files, n)

              {:ok, %File.Stat{type: :regular, links: links}} when links <= 1 ->
                if n >= 19_999, do: {:error, "專案檔案數超過列出上限。"}, else: {:ok, [path | files], n + 1}

              _ ->
                {:ok, files, n}
            end
          else
            _ -> {:ok, files, n}
          end

        case result do
          {:ok, next, total} -> {:cont, {:ok, next, total}}
          {:error, _} = error -> {:halt, error}
        end
      end)
    end
  end

  defp message(reason) when is_atom(reason), do: "檔案操作失敗：#{reason}"
  defp message(reason), do: reason
end
