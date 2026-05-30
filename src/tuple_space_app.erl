-module(tuple_space_app).

-behaviour(application).

-export([start/2, stop/1]).

start(_Type, _Args) ->
    tuple_space_sup:start_link().

stop(_State) ->
    ok.
