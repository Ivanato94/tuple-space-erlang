-module(ts_match).

-export([matches/2, flat_tuple/1]).

matches(Pattern, Tuple) when is_tuple(Pattern), is_tuple(Tuple) ->
    case {flat_tuple(Pattern), flat_tuple(Tuple)} of
        {true, true} ->
            match_lists(tuple_to_list(Pattern), tuple_to_list(Tuple));
        _ -> false
    end;
matches(_, _) -> false.

flat_tuple(T) when is_tuple(T) ->
    not lists:any(fun is_tuple/1, tuple_to_list(T));
flat_tuple(_) -> false.

match_lists([], []) -> true;
match_lists(['_' | Ps], [_ | Vs]) -> match_lists(Ps, Vs);
match_lists([V  | Ps], [V | Vs]) -> match_lists(Ps, Vs);
match_lists(_, _) -> false.
