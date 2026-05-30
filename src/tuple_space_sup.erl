-module(tuple_space_sup).

-behaviour(supervisor).

-export([start_link/0, init/1]).

start_link() ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, []).

init([]) ->
    SupFlags = #{strategy => one_for_one, intensity => 3, period => 10},
    Children = [
        #{id => ts_spaces_sup,
          start => {ts_spaces_sup, start_link, []},
          restart => permanent,
          shutdown => infinity,
          type => supervisor,
          modules => [ts_spaces_sup]},
        #{id => ts_registry,
          start => {ts_registry, start_link, []},
          restart => permanent,
          shutdown => 5000,
          type => worker,
          modules => [ts_registry]}
    ],
    {ok, {SupFlags, Children}}.
