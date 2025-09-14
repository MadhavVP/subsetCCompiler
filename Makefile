#
# CS250
#
# simple.l: simple parser for the simple "C" language
#
# (C) Copyright Gustavo Rodriguez-Rivera grr@purdue.edu
#
# IMPORTANT: Do not post in Github or other public repository
#

all: scc 

scc: simple.l simple.y
	lex simple.l
	yacc -d simple.y
	gcc -g -o scc lex.yy.c y.tab.c

clean:
	rm -f scc lex.yy.c y.tab.c y.tab.h *.out *.output *.s *.scc *.gcc


