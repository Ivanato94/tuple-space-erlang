.PHONY: compile clean

APP = tuple_space
EBIN = ebin
REBAR3 = rebar3

compile:
	$(REBAR3) compile
	mkdir -p $(EBIN)
	cp -r _build/default/lib/$(APP)/ebin/* $(EBIN)/
	@echo "OK: beam in $(EBIN)/"

clean:
	$(REBAR3) clean
	rm -rf $(EBIN)/*.beam $(EBIN)/$(APP).app _build Mnesia*
