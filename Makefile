PROGS=f9dasm hex2bin mot2bin cmd2mot

CCFLAGS=-O2 -Wall -Wextra -D RB_VARIANT=1

all:	$(PROGS)

%:	%.c
	$(CC) $(CCFLAGS) $(<) -o $@

.PHONY clean:
	rm $(PROGS)
