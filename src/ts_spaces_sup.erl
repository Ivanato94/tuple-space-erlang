-module(ts_spaces_sup).

-behaviour(supervisor).

-export([start_link/0, start_space/1, stop_space/1]).

-export([init/1]).

start_link() ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, []).

start_space(Name) when is_atom(Name) ->
    case supervisor:start_child(?MODULE, [Name]) of
        {ok, _} -> ok;
        {error, {already_started, _}} -> ok;
        {error, Reason} -> {error, Reason}
    end.

stop_space(Name) when is_atom(Name) ->
    case whereis(Name) of
        undefined -> ok;
        Pid -> supervisor:terminate_child(?MODULE, Pid)
    end.

init([]) ->
    Flags = #{strategy => simple_one_for_one, intensity => 0, period => 1},
    Child = #{id => ts_space,
              start => {ts_space, start_link, []},
              restart => temporary,
              shutdown => 2000,
              type => worker,
              modules => [ts_space]},
    {ok, {Flags, [Child]}}.
