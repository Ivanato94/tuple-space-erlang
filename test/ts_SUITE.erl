-module(ts_SUITE).

-include_lib("common_test/include/ct.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1]).
-export([
    new_out_rd_in_test/1,
    rd_does_not_consume_test/1,
    timeout_test/1,
    flat_tuple_rejected_test/1,
    nodes_test/1,
    add_node_remove_node_test/1
]).

all() ->
    [
        new_out_rd_in_test,
        rd_does_not_consume_test,
        timeout_test,
        flat_tuple_rejected_test,
        nodes_test,
        add_node_remove_node_test
    ].

init_per_suite(Config) ->
    ok = test_helper:ensure_distribution(),
    {ok, _} = application:ensure_all_started(tuple_space),
    Config.

end_per_suite(_Config) ->
    application:stop(tuple_space),
    ok.

new_out_rd_in_test(_Config) ->
    Space = ct_ts_name(test_basic),
    ok = ts:new(Space),
    ok = ts:out(Space, {hello, 1}),
    {ok, {hello, 1}} = ts:rd(Space, {hello, '_'}),
    {ok, {hello, 1}} = ts:in(Space, {hello, '_'}),
    {err, timeout} = ts:in(Space, {missing, '_'}, 100),
    ok.

rd_does_not_consume_test(_Config) ->
    Space = ct_ts_name(test_rd),
    ok = ts:new(Space),
    ok = ts:out(Space, {keep, 42}),
    {ok, {keep, 42}} = ts:rd(Space, {keep, '_'}),
    {ok, {keep, 42}} = ts:rd(Space, {keep, '_'}),
    {ok, {keep, 42}} = ts:in(Space, {keep, '_'}),
    ok.

timeout_test(_Config) ->
    Space = ct_ts_name(test_timeout),
    ok = ts:new(Space),
    {err, timeout} = ts:rd(Space, {x, '_'}, 50),
    {err, timeout} = ts:in(Space, {y, '_'}, 50),
    ok.

flat_tuple_rejected_test(_Config) ->
    Space = ct_ts_name(test_flat),
    ok = ts:new(Space),
    {error, not_flat} = ts_space:out(Space, {{nested}, 1}),
    ok.

nodes_test(_Config) ->
    Space = ct_ts_name(test_nodes),
    ok = ts:new(Space),
    {ok, Nodes} = ts:nodes(Space),
    true = lists:member(node(), Nodes),
    ok.

add_node_remove_node_test(_Config) ->
    Space = ct_ts_name(test_cluster),
    case test_helper:start_slave() of
        {skip, Reason} ->
            {skip, Reason};
        Slave when is_atom(Slave) ->
            add_node_remove_node(Space, Slave)
    end.

add_node_remove_node(Space, Slave) ->
    try
        ok = ts:new(Space),
        ok = ts:out(Space, {shared, 1}),
        ok = ts:addNode(Space, Slave),
        {ok, Nodes1} = ts:nodes(Space),
        true = lists:member(node(), Nodes1),
        true = lists:member(Slave, Nodes1),
        {ok, {shared, 1}} = test_helper:rpc_call(Slave, ts, rd, [Space, {shared, '_'}]),
        ok = ts:removeNode(Space, Slave),
        {ok, Nodes2} = ts:nodes(Space),
        true = lists:member(node(), Nodes2),
        false = lists:member(Slave, Nodes2)
    after
        test_helper:stop_slave(Slave)
    end,
    ok.

ct_ts_name(Label) ->
    list_to_atom("ts_" ++ atom_to_list(Label) ++ "_" ++ integer_to_list(erlang:unique_integer([positive]))).
