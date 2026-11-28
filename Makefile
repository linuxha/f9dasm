PROGS=f9dasm hex2bin mot2bin cmd2mot

CCFLAGS=-O2 -Wall -Wextra -D RB_VARIANT=1

.PHONY: all clean test

all:	$(PROGS)

%:	%.c
	$(CC) $(CCFLAGS) $(<) -o $@

clean:
	rm -f $(PROGS)
	rm -rf test/out

# regression tests: builds its own standard-variant f9dasm, see test/run.sh
test:
	sh test/run.sh
