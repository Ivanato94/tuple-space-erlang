-module(ts_registry).

-behaviour(gen_server).

-export([start_link/0]).
-export([create_space/1, add_node/2, remove_node/2, list_nodes/1]).
-export([join_space/1, leave_space/1, sync_peers/0]).

-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2]).

-define(NODES_TABLE, ts_nodes).

start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

create_space(Name) ->
    gen_server:call(?MODULE, {create_space, Name}).

add_node(Space, RemoteNode) ->
    gen_server:call(?MODULE, {add_node, Space, RemoteNode}).

remove_node(Space, RemoteNode) ->
    gen_server:call(?MODULE, {remove_node, Space, RemoteNode}).

list_nodes(Space) ->
    gen_server:call(?MODULE, {list_nodes, Space}).

join_space(Space) ->
    gen_server:call(?MODULE, {join_space, Space}).

sync_peers() ->
    gen_server:call(?MODULE, sync_peers).

leave_space(Space) ->
    gen_server:call(?MODULE, {leave_space, Space}).

init([]) ->
    process_flag(trap_exit, true),
    case init_mnesia() of
        ok -> {ok, #{}};
        {error, Reason} -> {stop, Reason}
    end.

handle_call({create_space, Name}, _From, State) ->
    {reply, do_create_space(Name), State};
handle_call({join_space, Space}, _From, State) ->
    {reply, do_join_space(Space), State};
handle_call({leave_space, Space}, _From, State) ->
    {reply, do_leave_space(Space), State};
handle_call({add_node, Space, RemoteNode}, _From, State) ->
    {reply, do_add_node(Space, RemoteNode), State};
handle_call({remove_node, Space, RemoteNode}, _From, State) ->
    {reply, do_remove_node(Space, RemoteNode), State};
handle_call({list_nodes, Space}, _From, State) ->
    {reply, {ok, nodes_in_space(Space)}, State};
handle_call(sync_peers, _From, State) ->
    {reply, do_sync_peers(), State};
handle_call(_Req, _From, State) ->
    {reply, {error, bad_request}, State}.

handle_cast(_Msg, State) -> {noreply, State}.
handle_info(_Info, State) -> {noreply, State}.
terminate(_Reason, _State) -> ok.

init_mnesia() ->
    try
        ok = ensure_mnesia_running(),
        ok = sync_cluster(),
        ok = ensure_disc_schema(),
        ok = ensure_nodes_table(),
        ok = wait_tables(disc_tables(), 5000),
        ok = restart_local_spaces(),
        ok
    catch
        error:{badmatch, Err} -> {error, Err};
        _:Err -> {error, Err}
    end.

ensure_mnesia_running() ->
    mnesia:start(),
    wait_mnesia(start).

wait_mnesia(start) ->
    case mnesia:system_info(is_running) of
        yes -> ok;
        starting -> timer:sleep(200), wait_mnesia(start);
        _ -> {error, mnesia_not_running}
    end;
wait_mnesia(stop) ->
    case mnesia:system_info(is_running) of
        no -> ok;
        stopping -> timer:sleep(200), wait_mnesia(stop);
        _ -> {error, mnesia_not_stopped}
    end.

do_sync_peers() ->
    case mnesia:change_config(extra_db_nodes, nodes()) of
        {ok, _} -> ok;
        {error, {merge_schema_failed, _} = E} -> {error, E};
        {error, Reason} -> {error, Reason}
    end.

sync_cluster() ->
    case do_sync_peers() of
        ok -> ok;
        {error, {merge_schema_failed, _}} ->
            mnesia:stop(),
            ok = wait_mnesia(stop),
            ok = mnesia:delete_schema([node()]),
            ok = ensure_mnesia_running(),
            {ok, _} = mnesia:change_config(extra_db_nodes, nodes()),
            ok;
        {error, Reason} -> {error, Reason}
    end.

ensure_disc_schema() ->
    mnesia_ok(mnesia:change_table_copy_type(schema, node(), disc_copies)).

ensure_nodes_table() ->
    case lists:member(?NODES_TABLE, mnesia:system_info(tables)) of
        true -> ensure_local_copy(?NODES_TABLE);
        false ->
            mnesia_ok(mnesia:create_table(?NODES_TABLE,
                [{type, bag}, {disc_copies, [node()]}]))
    end.

ensure_local_copy(Table) ->
    case mnesia:table_info(Table, storage_type) of
        disc_copies -> ok;
        _ -> mnesia_ok(mnesia:add_table_copy(Table, node(), disc_copies))
    end.

disc_tables() ->
    lists:filter(
        fun(T) -> mnesia:table_info(T, storage_type) =:= disc_copies end,
        mnesia:system_info(tables)
    ).

wait_tables(Tables, Timeout) ->
    case mnesia:wait_for_tables(Tables, Timeout) of
        ok -> force_load(Tables), ok;
        {timeout, Missing} -> force_load(Missing), ok
    end.

force_load(Tables) ->
    lists:foreach(fun mnesia:force_load_table/1, Tables).

mnesia_ok({atomic, ok}) -> ok;
mnesia_ok({aborted, {already_exists, _, _}}) -> ok;
mnesia_ok({aborted, {already_exists, _}}) -> ok;
mnesia_ok({aborted, Reason}) -> {error, Reason}.

restart_local_spaces() ->
    {atomic, Rows} = mnesia:transaction(fun() ->
        mnesia:match_object({?NODES_TABLE, '_', node()})
    end),
    lists:foreach(fun({_, Space, _}) -> ts_spaces_sup:start_space(Space) end, Rows),
    ok.

space_exists(Space) ->
    lists:member(Space, mnesia:system_info(tables)).

nodes_in_space(Space) ->
    case mnesia:transaction(fun() -> mnesia:read(?NODES_TABLE, Space) end) of
        {atomic, Rows} -> lists:usort([N || {_, _, N} <- Rows]);
        _ -> []
    end.

member(Node, Space) ->
    lists:member(Node, nodes_in_space(Space)).

write_membership(Space) ->
    mnesia:transaction(fun() -> mnesia:write({?NODES_TABLE, Space, node()}) end).

delete_membership(Space) ->
    mnesia:transaction(fun() -> mnesia:delete_object({?NODES_TABLE, Space, node()}) end).

require_member(Space, Fun) ->
    case member(node(), Space) of
        true -> Fun();
        false -> {error, {not_member, node(), Space}}
    end.

do_create_space(Name) ->
    case space_exists(Name) of
        true -> {error, {already_exists, Name}};
        false ->
            case mnesia:create_table(Name, [{type, bag}, {disc_copies, [node()]}]) of
                {atomic, ok} ->
                    case write_membership(Name) of
                        {atomic, ok} ->
                            ts_spaces_sup:start_space(Name),
                            ok;
                        {aborted, Reason} -> {error, Reason}
                    end;
                {aborted, Reason} -> {error, Reason}
            end
    end.

do_add_node(Space, RemoteNode) ->
    require_member(Space, fun() -> do_add_node_connected(Space, RemoteNode) end).

do_add_node_connected(Space, RemoteNode) ->
    try
        case gen_server:call({?MODULE, RemoteNode}, {join_space, Space}, 15000) of
            ok -> ok;
            {error, _} = Err -> Err
        end
    catch
        exit:{{nodedown, RemoteNode}, _} -> {error, {nodedown, RemoteNode}};
        exit:Reason -> {error, Reason}
    end.

do_remove_node(Space, RemoteNode) ->
    require_member(Space, fun() ->
        try
            case gen_server:call({?MODULE, RemoteNode}, {leave_space, Space}, 15000) of
                ok -> ok;
                {error, _} = Err -> Err
            end
        catch
            exit:{{nodedown, RemoteNode}, _} -> {error, {nodedown, RemoteNode}};
            exit:Reason -> {error, Reason}
        end
    end).

do_join_space(Space) ->
    case space_exists(Space) of
        false -> {error, {no_such_space, Space}};
        true ->
            case member(node(), Space) of
                true -> {error, {already_member, node(), Space}};
                false ->
                    case mnesia:add_table_copy(Space, node(), disc_copies) of
                        {atomic, ok} -> finish_join_space(Space);
                        {aborted, {already_exists, Space, _}} -> finish_join_space(Space);
                        {aborted, Reason} -> {error, Reason}
                    end
            end
    end.

finish_join_space(Space) ->
    case write_membership(Space) of
        {atomic, ok} ->
            ts_spaces_sup:start_space(Space),
            ok;
        {aborted, Reason} -> {error, Reason}
    end.

do_leave_space(Space) ->
    case member(node(), Space) of
        false -> {error, {not_member, node(), Space}};
        true ->
            ts_spaces_sup:stop_space(Space),
            case mnesia:del_table_copy(Space, node()) of
                {atomic, ok} ->
                    case delete_membership(Space) of
                        {atomic, ok} -> ok;
                        {aborted, Reason} -> {error, Reason}
                    end;
                {aborted, Reason} -> {error, Reason}
            end
    end.
