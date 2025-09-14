/*
 * CS250
 *
 * simple.y: simple parser for the simple "C" language
 * 
 * (C) Copyright Gustavo Rodriguez-Rivera grr@purdue.edu
 *
 * IMPORTANT: Do not post in Github or other public repository
 */

%token	<string_val> WORD

%token 	NOTOKEN LPARENT RPARENT LBRACE RBRACE LCURLY RCURLY COMA SEMICOLON EQUAL STRING_CONST LONG LONGSTAR VOID CHARSTAR CHARSTARSTAR INTEGER_CONST AMPERSAND OROR ANDAND EQUALEQUAL NOTEQUAL LESS GREAT LESSEQUAL GREATEQUAL PLUS MINUS TIMES DIVIDE PERCENT IF ELSE WHILE DO FOR CONTINUE BREAK RETURN QUESTION COLON SWITCH CASE DEFAULT

%union	{
		char   *string_val;
		int nargs;
		int my_nlabel;
	}

%{
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int yylex();
int yyerror(const char * s);

extern int line_number;
const char * input_file;
char * asm_file;
FILE * fasm;
FILE * fp;

#define MAX_ARGS 5
int nargs;
char * args_table[MAX_ARGS];

int localType = 0;
int globalType = 0;
int currType = 0;

#define MAX_GLOBALS 100
int nglobals = 0;
char * global_vars_table[MAX_GLOBALS];
int global_type_table[MAX_GLOBALS];

#define MAX_LOCALS 100
int nlocals = 0;
char * local_vars_table[MAX_LOCALS];
int local_type_table[MAX_LOCALS];

#define MAX_STRINGS 100
int nstrings = 0;
char * string_table[MAX_STRINGS];

char *regStk[]={ "rbx", "r10", "r13", "r14", "r15"};
char nregStk = sizeof(regStk)/sizeof(char*);

char *byteStk[]={ "bl", "r10b", "r13b", "r14b", "r15b"};
char nbyteStk = sizeof(byteStk)/sizeof(char*);

char *regArgs[]={ "rdi", "rsi", "rdx", "rcx", "r8", "r9"};
char nregArgs = sizeof(regArgs)/sizeof(char*);

char *currScope = NULL;
char *currOutScope = NULL;

int maxRegsUsed = 0;

int top = 0;

int nargs =0;
 
int nlabel = 0;

%}

%%

goal:	program
	;

program :
        function_or_var_list;

function_or_var_list:
        function_or_var_list function
        | function_or_var_list global_var
        | /*empty */
	;

function:
         var_type WORD
         {
		 //fprintf(fasm, ".p2align 4\n");
		 fprintf(fasm, "\t.text\n");
		 fprintf(fasm, ".globl %s\n", $2);
		 fprintf(fasm, ".p2align 4,,15\n");
		 fprintf(fasm, "%s:\n", $2);

		 fprintf(fasm, "\t# Save Frame pointer\n");
		 fprintf(fasm, "\tpushq %%rbp\n");
         fprintf(fasm, "\tmovq %%rsp,%%rbp\n");
		 fprintf(fasm, "# Space for locals\n");
		 fprintf(fasm, "\tsubq $%d, %%rsp\n", MAX_LOCALS * 8);
		 fprintf(fasm, "# Save registers. \n");
		 fprintf(fasm, "# Push one extra to align stack to 16bytes\n");
                 fprintf(fasm, "\tpushq %%rbx\n");
		 fprintf(fasm, "\tpushq %%rbx\n");
		 fprintf(fasm, "\tpushq %%r10\n");
		 fprintf(fasm, "\tpushq %%r13\n");
		 fprintf(fasm, "\tpushq %%r14\n");
		 fprintf(fasm, "\tpushq %%r15\n");
		 nlocals = 0;
		 top = 0;
		 nargs = 0;
	 }
	 LPARENT arguments RPARENT compound_statement
         {
		 fprintf(fasm, "# Restore registers\n");
		 fprintf(fasm, "\tpopq %%r15\n");
		 fprintf(fasm, "\tpopq %%r14\n");
		 fprintf(fasm, "\tpopq %%r13\n");
		 fprintf(fasm, "\tpopq %%r10\n");
		 fprintf(fasm, "\tpopq %%rbx\n");
                 fprintf(fasm, "\tpopq %%rbx\n");
		 fprintf(fasm, "# Restore local space\n");
		 fprintf(fasm, "\taddq $%d, %%rsp\n", MAX_LOCALS * 8);
                 fprintf(fasm, "\tleave\n");
		 fprintf(fasm, "\tret\n");
         }
	;

arg_list:
         arg
         | arg_list COMA arg
	 ;

arguments:
         arg_list
	 | /*empty*/
	 ;

arg: var_type WORD {
	local_type_table[nlocals] = currType;
	char *aname = $2;
	local_vars_table[nlocals] = aname;
	if (nargs < nregArgs) {
		fprintf(fasm, "\tmovq %%%s, -%d(%%rbp)\n", regArgs[nargs], (nlocals + 1) * 8);
	} else {
		fprintf(fasm, "\tmovq %d(%%rbp), %%rax\n", (nlocals - nregArgs + 2) * 8);
		fprintf(fasm, "\tmovq %%rax, -%d(%%rbp)\n", (nlocals + 1) * 8);
	}
	nargs++;
	nlocals++;
};

global_var: var_type global_var_list SEMICOLON;

global_var_list: WORD {
	char *vname = $1;
	fprintf(fasm, "\t.data\n");
	fprintf(fasm, "\t.comm %s, 8 # %s is is a %d\n", vname, vname, globalType);
	global_vars_table[nglobals] = vname;
	global_type_table[nglobals] = currType;
	nglobals++;
	line_number += 2;
        }
| global_var_list COMA WORD {
	char *vname = $3;
	fprintf(fasm, "\t.comm %s, 8\n", vname);
	global_vars_table[nglobals] = vname;
	global_type_table[nglobals] = currType;
	nglobals++;
	line_number++;
}
        ;

var_type: CHARSTAR {
	currType = CHARSTAR;
} | CHARSTARSTAR {
	currType = CHARSTARSTAR;
} | LONG {
	currType = LONG;
} | LONGSTAR {
	currType = LONGSTAR;
} | VOID {
	currType = VOID;
} ;

assignment:
         WORD EQUAL expression {
			char *vname = $1;
			int local_var = 1;
			if (top <= nregStk) {
				for (int j = 0; j < nglobals; j++) {
					if (!strcmp(vname, global_vars_table[j])) {
						fprintf(fasm, "\t#Global assignment: %s=%%rbx\n", vname);
						fprintf(fasm, "\tmovq %%%s, %s\n", regStk[top - 1], vname);
						top--;
						local_var = 0;
						break;
					}
				}
				if (local_var) {
					fprintf(fasm, "\t#Local assignment: %s=%%rbx\n", vname);
					for (int j = nlocals - 1; j >= 0; j--) {
						if (!strcmp(vname, local_vars_table[j])) {
							fprintf(fasm, "\tmovq %%%s, -%d(%%rbp)\n", regStk[top - 1], (j + 1) * 8);
							top--;
							break;
						}
					}
				}
			} else {
				for (int j = 0; j < nglobals; j++) {
					if (!strcmp(vname, global_vars_table[j])) {
						fprintf(fasm, "\t#Global assignment: %s=%%rbx\n", vname);
						fprintf(fasm, "\tpopq %%rax\n");
						fprintf(fasm, "\tmovq %%rax, %s\n", vname);
						top--;
						local_var = 0;
						break;
					}
				}
				if (local_var) {
					fprintf(fasm, "\t#Local assignment: %s=%%rbx\n", vname);
					for (int j = nlocals - 1; j >= 0; j--) {
						if (!strcmp(vname, local_vars_table[j])) {
							fprintf(fasm, "\tpopq %%rax\n");
							fprintf(fasm, "\tmovq %%rax, -%d(%%rbp)\n", (j + 1) * 8);
							top--;
							break;
						}
					}
				}
			}
		 }
	 | WORD LBRACE expression RBRACE EQUAL expression {
		char *vname = $1;
		int local_var = 1;
		int is_charstar = 0;
		fprintf(fasm, "\t# %s[%%%s]\n", regStk[top - 1], vname);
		for (int j = 0; j < nglobals; j++) {
			if (!strcmp(vname, global_vars_table[j])) {
				fprintf(fasm, "\t# %s is global\n", vname);
				fprintf(fasm, "\tmovq %s, %%rax\n", vname);
				fprintf(fasm, "# charstar=%d, gtt[j]=%d\n", CHARSTAR, global_type_table[j]);
				if (global_type_table[j] == CHARSTAR) {
						is_charstar = 1;
						fprintf(fasm, "# %s is char *\n", vname);
				}
				local_var = 0;
				break;
			}
		}
		if (local_var) {
			fprintf(fasm, "\t# %s is global\n", vname);
			for (int j = nlocals - 1; j >= 0; j--) {
				if (!strcmp(vname, local_vars_table[j])) {
					fprintf(fasm, "\tmovq -%d(%%rbp), %%rax\n", (j + 1) * 8);
					if (local_type_table[j] == CHARSTAR) {
						is_charstar = 1;
					}
				}
			}
		}
		if (is_charstar) {
			fprintf(fasm, "\tlea (%%rax, %%%s, 1), %%rax\n", regStk[top - 2]);
			fprintf(fasm, "\tmovb %%%s, (%%rax)\n", byteStk[top - 1]);
		} else {
			//fprintf(fasm, "\tshlq $0x3 , %%%s\n", regStk[top - 2]);
			//fprintf(fasm, "\taddq %%%s, %%rax\n", regStk[top - 2]);
			fprintf(fasm, "\tlea (%%rax, %%%s, 8), %%rax\n", regStk[top - 2]);
			fprintf(fasm, "\tmovq %%%s, (%%rax)\n", regStk[top - 1]);
		}
		top-=2;
	 }
	 ;

call :
         WORD LPARENT  call_arguments RPARENT {
		 char * funcName = $<string_val>1;
		 int nargs = $<nargs>3;
		 int i;
		 fprintf(fasm,"     # func=%s nargs=%d\n", funcName, nargs);
     		 fprintf(fasm,"     # Move values from reg stack to reg args\n");
		 if (top < nregStk) {
		 	for (i=nargs-1; i>=0; i--) {
				top--;
				fprintf(fasm, "\tmovq %%%s, %%%s\n",
				  regStk[top], regArgs[i]);
		 	}
		 } else {
			int numStack = top - nregStk;
			for (int i = 0; i < numStack - 2; i++) {
				fprintf(fasm, "\tmovq %d(%%rsp), %%rax\n", ((i * 2) + 1) * 8);
				//fprintf(fasm, "\tpushq %%rax\n");
				fprintf(fasm, "\tpushq %%rax\n");
			}
			fprintf(fasm, "\tmovq %d(%%rsp), %%r9\n", (((numStack - 2) * 2) + 1 )* 8);
			for (i = 0; i < nregStk; i++) {
				fprintf(fasm, "\tmovq %%%s, %%%s\n",
				  regStk[i], regArgs[i]);
		 	}
			top = 0;
		 }
		 if (!strcmp(funcName, "printf")) {
			 // printf has a variable number of arguments
			 // and it need the following
			 fprintf(fasm, "\tmovl    $0, %%eax\n");
		 }
		 fprintf(fasm, "\tcall %s\n", funcName);
		 fprintf(fasm, "\tmovq %%rax, %%%s\n", regStk[top]);
		 top++;
		 if (top >= nregStk) {
			for (i = 0; i < (nargs - 5) * 2; i++) {
				fprintf(fasm, "\tpopq %%rax\n");
			}
		 }
         }
      ;

call_arg_list:
         expression {
		$<nargs>$=1;
	 }
         | call_arg_list COMA expression {
		$<nargs>$++;
	 }

	 ;

call_arguments:
         call_arg_list { $<nargs>$=$<nargs>1; }
	 | /*empty*/ { $<nargs>$=0;}
	 ;

expression :
         ternary_expr
		| logical_or_expr
	 ;

ternary_expr :
		expression {
			fprintf(fasm, "\tmovq $0x0, %%rax\n");
			fprintf(fasm, "\ttestq %%%s, %%%s\n", regStk[top - 1], regStk[top - 1]);
			top--;
			fprintf(fasm, "\tje ternfalse\n");
		} QUESTION expression {
			fprintf(fasm, "\tjmp ternout\n");
			fprintf(fasm, "ternfalse:\n");
		} COLON expression {
			fprintf(fasm, "\tmovq %%%s, %%%s\n", regStk[top - 1], regStk[top - 2]);
			fprintf(fasm, "\tternout:\n");
			top--; 
		} 
	;

logical_or_expr:
         logical_and_expr
	 | logical_or_expr {
		//Short circuit logic
		if (top <= nregStk) {
			fprintf(fasm, "\tmovq $0x0, %%r11\n");
			fprintf(fasm, "\tcmpq $0x0, %%%s\n", regStk[top - 1]);
			fprintf(fasm, "\tmovq $0x1, %%%s\n", regStk[top - 1]);
			fprintf(fasm, "\tcmove %%r11, %%%s\n", regStk[top - 1]);
		} else {
			fprintf(fasm, "\tpopq %%rax\n");
			fprintf(fasm, "\tmovq $0x0, %%r11\n");
			fprintf(fasm, "\tcmpq $0x0, %%rax\n");
			//fprintf(fasm, "\tmovq $0x1, %%rax\n");
			fprintf(fasm, "\tcmove %%r11, %%rax\n");
			fprintf(fasm, "\tpushq %%rax\n");
		}
		$<my_nlabel>1 = nlabel;
		nlabel++;
		fprintf(fasm, "\tjne shortCircuit%d\n", $<my_nlabel>1);
	 } OROR logical_and_expr {
		if (top <= nregStk) {
			fprintf(fasm, "# %%%s || %%%s\n", regStk[top - 2], regStk[top - 1]);
			//If we do a bitwise 'or' and have bits still on... (but will still set 1 for consistencies sake)
			fprintf(fasm, "\tmovq $0x1, %%rax\n");
			fprintf(fasm, "\torq %%%s, %%%s\n", regStk[top - 1], regStk[top - 2]);
			fprintf(fasm, "\tcmovne %%rax, %%%s\n", regStk[top - 2]);
			top--;
		} else {
			fprintf(fasm, "\tpopq %%rax #pop the rax we just put on because it has already evaluated to 0\n");
			top--;
			if (top <= nregStk) {
				fprintf(fasm, "\tmovq $0x1, %%rax\n");
				fprintf(fasm, "\tcmpq $0x0, %%%s\n", regStk[top - 1]);
				fprintf(fasm, "\tcmovne %%rax, %%%s\n", regStk[top - 1]);
			} else {
				fprintf(fasm, "\tpopq %%rax\n");
				fprintf(fasm, "\tmovq $0x1, %%r11\n");
				fprintf(fasm, "\tcmpq $0x0, %%rax\n");
				fprintf(fasm, "\tcomvne %%r11, %%rax\n");
				fprintf(fasm, "\tpushq %%rax\n");
			}
			fprintf(fasm, "\tpopq %%rax #pop the next\n");
		}
		fprintf(fasm, "\tshortCircuit%d:\n", $<my_nlabel>1);
	 }
	 ;

logical_and_expr:
         equality_expr
	 | logical_and_expr {
		//Short circuit logic
		if (top <= nregStk) {
			fprintf(fasm, "\tcmpq $0x0, %%%s\n", regStk[top - 1]);
		} else {
			fprintf(fasm, "\tpopq %%rax\n");
			fprintf(fasm, "\tcmpq $0x0, %%rax\n");
			//fprintf(fasm, "\tpushq %%rax\n");
			fprintf(fasm, "\tpushq %%rax\n");
		}
		$<my_nlabel>1 = nlabel;
		nlabel++;
		fprintf(fasm, "\tje shortCircuit%d\n", $<my_nlabel>1);
	 } ANDAND equality_expr {
		if (top <= nregStk) {
			fprintf(fasm, "# %%%s && %%%s\n", regStk[top - 2], regStk[top - 1]);
			//If we do a bitwise 'and' and have bits still on... (but will still set 1 for consistencies sake)
			fprintf(fasm, "\tmovq $0x1, %%rax\n");
			fprintf(fasm, "\tcmpq $0x0, %%%s\n", regStk[top - 1]); //regStk[top - 1] checked already
			fprintf(fasm, "\tcmovne %%rax, %%%s\n", regStk[top - 2]);
			fprintf(fasm, "\tmovq $0x0, %%rax\n");
			fprintf(fasm, "\tcmove %%rax, %%%s\n", regStk[top - 2]);
			top--;
		} else {
			fprintf(fasm, "\tpopq %%rax #pop the rax we just put on because it has already evaluated to 0\n");
			top--;
			if (top <= nregStk) {
				fprintf(fasm, "\tmovq $0x1, %%rax\n");
				fprintf(fasm, "\tcmpq $0x0, %%%s\n", regStk[top - 1]);
				fprintf(fasm, "\tcmovne %%rax, %%%s\n", regStk[top - 1]);
			} else {
				fprintf(fasm, "\tpopq %%rax\n");
				fprintf(fasm, "\tmovq $0x1, %%r11\n");
				fprintf(fasm, "\tcmpq $0x0, %%rax\n");
				fprintf(fasm, "\tcomvne %%r11, %%rax\n");
				fprintf(fasm, "\tpushq %%rax\n");
			}
			fprintf(fasm, "\tpopq %%rax #pop the next\n");
		}
		fprintf(fasm, "\tshortCircuit%d:\n", $<my_nlabel>1);
	 }
	 ;

equality_expr:
         relational_expr
	 | equality_expr EQUALEQUAL relational_expr {
		fprintf(fasm, "# %%%s == %%%s\n", regStk[top - 2], regStk[top - 1]);
		if (top <= nregStk) {
			fprintf(fasm, "\tmovq $0x0, %%rax\n");
			fprintf(fasm, "\tcmpq %%%s, %%%s\n", regStk[top - 1], regStk[top - 2]);
			fprintf(fasm, "\tmovq $0x1, %%%s\n", regStk[top - 2]);
			fprintf(fasm, "\tcmovne %%rax, %%%s\n", regStk[top - 2]);
			top--;
		} else {
			fprintf(fasm, "\tpopq %%rax\n");
			top--;
			if (top <= nregStk) {
				fprintf(fasm, "\tmovq $0x0, %%r11\n");
				fprintf(fasm, "\tcmpq %%rax, %%%s\n", regStk[top - 1]);
				fprintf(fasm, "\tmovq $0x1, %%%s\n", regStk[top - 1]);
				fprintf(fasm, "\tcmovne %%r11, %%%s\n", regStk[top - 1]);
			} else {
				fprintf(fasm, "\tpopq %%r11\n");
				fprintf(fasm, "\tcmpq %%rax, %%r11\n");
				fprintf(fasm, "\tmovq $0x1, %%rax\n");
				fprintf(fasm, "\tmovq $0x0, %%r11\n");
				fprintf(fasm, "\tcmovne %%r11, %%rax\n");
				fprintf(fasm, "\tpushq %%rax\n");
			}
		}
	 }
	 | equality_expr NOTEQUAL relational_expr {
		fprintf(fasm, "# %%%s != %%%s\n", regStk[top - 2], regStk[top - 1]);
		if (top < nregStk) {
			fprintf(fasm, "\tmovq $0x0, %%rax\n");
			fprintf(fasm, "\tcmpq %%%s, %%%s\n", regStk[top - 1], regStk[top - 2]);
			fprintf(fasm, "\tmovq $0x1, %%%s\n", regStk[top - 2]);
			//fprintf(fasm, "\tmovq $0x0, %%%s\n", regStk[top - 2]);
			//fprintf(fasm, "\tsetne %%%s\n", byteStk[top - 2]);
			fprintf(fasm, "\tcmove %%rax, %%%s\n", regStk[top - 2]);
			top--;
		} else {
			fprintf(fasm, "\tpopq %%rax\n");
			top--;
			if (top <= nregStk) {
				fprintf(fasm, "\tmovq $0x0, %%r11\n");
				fprintf(fasm, "\tcmpq %%rax, %%%s\n", regStk[top - 1]);
				fprintf(fasm, "\tmovq $0x1, %%%s\n", regStk[top - 1]);
				fprintf(fasm, "\tcmove %%r11, %%%s\n", regStk[top - 1]);
			} else {
				fprintf(fasm, "\tpopq %%r11\n");
				fprintf(fasm, "\tcmpq %%rax, %%r11\n");
				fprintf(fasm, "\tmovq $0x1, %%rax\n");
				fprintf(fasm, "\tmovq $0x0, %%r11\n");
				fprintf(fasm, "\tcmove %%r11, %%rax\n");
				fprintf(fasm, "\tpushq %%rax\n");
			}
		}
	 }
	 ;

relational_expr:
         additive_expr
	 | relational_expr LESS additive_expr {
		fprintf(fasm, "# %%%s < %%%s\n", regStk[top - 2], regStk[top - 1]);
		if (top <= nregStk) {
			fprintf(fasm, "\tmovq $0x1, %%rax\n");
			fprintf(fasm, "\tcmpq %%%s, %%%s\n", regStk[top -1], regStk[top - 2]);
			//fprintf(fasm, "\tmovq $0x0, %%%s\n", regStk[top - 2]);
			//fprintf(fasm, "\tsetl %%%s\n", byteStk[top - 2]);
			fprintf(fasm, "\tcmovl %%rax, %%%s\n", regStk[top - 2]);
			fprintf(fasm, "\tmovq $0x0, %%rax\n");
			fprintf(fasm, "\tcmovge %%rax, %%%s\n", regStk[top - 2]);
			top--;
		} else {
			fprintf(fasm, "\tpopq %%rax\n");
			top--;
			if (top <= nregStk) {
				fprintf(fasm, "\tmovq $0x0, %%r11\n");
				fprintf(fasm, "\tcmpq %%rax, %%%s\n", regStk[top - 1]);
				fprintf(fasm, "\tmovq $0x1, %%%s\n", regStk[top - 1]);
				fprintf(fasm, "\tcmoge %%r11, %%%s\n", regStk[top - 1]);
			} else {
				fprintf(fasm, "\tpopq %%r11\n");
				fprintf(fasm, "\tcmpq %%rax, %%r11\n");
				fprintf(fasm, "\tmovq $0x1, %%rax\n");
				fprintf(fasm, "\tmovq $0x0, %%r11\n");
				fprintf(fasm, "\tcmovge %%r11, %%rax\n");
				fprintf(fasm, "\tpushq %%rax\n");
			}
		}
	 }
	 | relational_expr GREAT additive_expr {
		fprintf(fasm, "# %%%s > %%%s\n", regStk[top - 2], regStk[top - 1]);
		if (top <= nregStk) {
			fprintf(fasm, "\tmovq $0x1, %%rax\n");
			fprintf(fasm, "\tcmpq %%%s, %%%s\n", regStk[top -1], regStk[top - 2]);
			//fprintf(fasm, "\tmovq $0x0, %%%s\n", regStk[top - 2]);
			//fprintf(fasm, "\tsetg %%%s\n", byteStk[top - 2]);
			fprintf(fasm, "\tcmovg %%rax, %%%s\n", regStk[top - 2]);
			fprintf(fasm, "\tmovq $0x0, %%rax\n");
			fprintf(fasm, "\tcmovle %%rax, %%%s\n", regStk[top - 2]);
			top--;
		} else {
			fprintf(fasm, "\tpopq %%rax\n");
			top--;
			if (top <= nregStk) {
				fprintf(fasm, "\tmovq $0x0, %%r11\n");
				fprintf(fasm, "\tcmpq %%rax, %%%s\n", regStk[top - 1]);
				fprintf(fasm, "\tmovq $0x1, %%%s\n", regStk[top - 1]);
				fprintf(fasm, "\tcmovle %%r11, %%%s\n", regStk[top - 1]);
			} else {
				fprintf(fasm, "\tpopq %%r11\n");
				fprintf(fasm, "\tcmpq %%rax, %%r11\n");
				fprintf(fasm, "\tmovq $0x1, %%rax\n");
				fprintf(fasm, "\tmovq $0x0, %%r11\n");
				fprintf(fasm, "\tcmovle %%r11, %%rax\n");
				fprintf(fasm, "\tpushq %%rax\n");
			}
		}
	 }
	 | relational_expr LESSEQUAL additive_expr {
		fprintf(fasm, "# %%%s < %%%s\n", regStk[top - 2], regStk[top - 1]);
		if (top <= nregStk) {
			fprintf(fasm, "\tmovq $0x1, %%rax\n");
			fprintf(fasm, "\tcmpq %%%s, %%%s\n", regStk[top -1], regStk[top - 2]);
			fprintf(fasm, "\tcmovle %%rax, %%%s\n", regStk[top - 2]);
			fprintf(fasm, "\tmovq $0x0, %%rax\n");
			fprintf(fasm, "\tcmovg %%rax, %%%s\n", regStk[top - 2]);
			top--;
		} else {
			fprintf(fasm, "\tpopq %%rax\n");
			top--;
			if (top <= nregStk) {
				fprintf(fasm, "\tmovq $0x0, %%r11\n");
				fprintf(fasm, "\tcmpq %%rax, %%%s\n", regStk[top - 1]);
				fprintf(fasm, "\tmovq $0x1, %%%s\n", regStk[top - 1]);
				fprintf(fasm, "\tcmovg %%r11, %%%s\n", regStk[top - 1]);
			} else {
				fprintf(fasm, "\tpopq %%r11\n");
				fprintf(fasm, "\tcmpq %%rax, %%r11\n");
				fprintf(fasm, "\tmovq $0x1, %%rax\n");
				fprintf(fasm, "\tmovq $0x0, %%r11\n");
				fprintf(fasm, "\tcmovg %%r11, %%rax\n");
				fprintf(fasm, "\tpushq %%rax\n");
			}
		}
	 }
	 | relational_expr GREATEQUAL additive_expr {
		fprintf(fasm, "# %%%s < %%%s\n", regStk[top - 2], regStk[top - 1]);
		if (top < nregStk) {
			fprintf(fasm, "\tmovq $0x1, %%rax\n");
			fprintf(fasm, "\tcmpq %%%s, %%%s\n", regStk[top -1], regStk[top - 2]);
			fprintf(fasm, "\tcmovge %%rax, %%%s\n", regStk[top - 2]);
			fprintf(fasm, "\tmovq $0x0, %%rax\n");
			fprintf(fasm, "\tcmovl %%rax, %%%s\n", regStk[top - 2]);
			top--;
		} else {
			fprintf(fasm, "\tpopq %%rax\n");
			top--;
			if (top <= nregStk) {
				fprintf(fasm, "\tmovq $0x0, %%r11\n");
				fprintf(fasm, "\tcmpq %%rax, %%%s\n", regStk[top - 1]);
				fprintf(fasm, "\tmovq $0x1, %%%s\n", regStk[top - 1]);
				fprintf(fasm, "\tcmovl %%r11, %%%s\n", regStk[top - 1]);
			} else {
				fprintf(fasm, "\tpopq %%r11\n");
				fprintf(fasm, "\tcmpq %%rax, %%r11\n");
				fprintf(fasm, "\tmovq $0x1, %%rax\n");
				fprintf(fasm, "\tmovq $0x0, %%r11\n");
				fprintf(fasm, "\tcmovl %%r11, %%rax\n");
				fprintf(fasm, "\tpushq %%rax\n");
			}
		}
	 }
	 ;

additive_expr:
          multiplicative_expr
	  | additive_expr PLUS multiplicative_expr {
		fprintf(fasm,"\n\t# +\n");
		if (top <= nregStk) {
			fprintf(fasm, "\taddq %%%s,%%%s\n", regStk[top-1], regStk[top-2]);
			top--;
		} else {
			fprintf(fasm, "\tpopq %%rax\n");
			top--;
			if (top <= nregStk) {
				fprintf(fasm, "\taddq %%rax, %%%s\n", regStk[top - 1]);
			} else {
				fprintf(fasm, "\tpopq %%r11\n");
				fprintf(fasm, "\taddq %%rax, %%r11\n");
				fprintf(fasm, "\tpushq %%r11\n");
			}
		}
	  }
	  | additive_expr MINUS multiplicative_expr {
		fprintf(fasm, "\n\t# -\n");
		if (top < nregStk) {
			fprintf(fasm, "\tsubq %%%s, %%%s\n", regStk[top - 1], regStk[top - 2]);
			top--;
		} else {
			fprintf(fasm, "\tpopq %%rax\n");
			top--;
			if (top <= nregStk) {
				fprintf(fasm, "\tsubq %%rax, %%%s\n", regStk[top - 1]);
			} else {
				fprintf(fasm, "\tpopq %%r11\n");
				fprintf(fasm, "\tsubq %%rax, %%r11\n");
				fprintf(fasm, "\tpushq %%r11\n");
			}
		}
	  }
	  ;

multiplicative_expr:
          primary_expr
	  | multiplicative_expr TIMES primary_expr {
		fprintf(fasm,"\n\t# *\n");
		if (top <= nregStk) {
			fprintf(fasm, "\timulq %%%s,%%%s\n", 
				regStk[top-1], regStk[top-2]);
			top--;
		}  else {
			fprintf(fasm, "\tpopq %%rax\n");
			top--;
			if (top <= nregStk) {
				fprintf(fasm, "\timulq %%rax, %%%s\n", regStk[top - 1]);
			} else {
				fprintf(fasm, "\tpopq %%r11\n");
				fprintf(fasm, "\timulq %%rax, %%r11\n");
				fprintf(fasm, "\tpushq %%r11\n");
			}
		}
          }
	  | multiplicative_expr DIVIDE primary_expr {
		fprintf(fasm,"\n\t# /\n");
		if (top <= nregStk) {
			fprintf(fasm, "#Push current %%rdx to stack\n");
			fprintf(fasm, "\tpushq %%rdx\n");
			fprintf(fasm, "\tmovq %%%s, %%rax\n", regStk[top - 2]);
			fprintf(fasm, "\t cqto\n");
			fprintf(fasm, "\tidivq %%%s\n", regStk[top-1]);
			fprintf(fasm, "\tmovq %%rax, %%%s\n", regStk[top - 2]);
			top--;
			fprintf(fasm, "#Restore %%rdx to stack\n");
			fprintf(fasm, "\tpopq %%rdx\n");
		} else {
			fprintf(fasm, "\tpopq %%r11\n");
			top--;
			if (top <= nregStk) {
				fprintf(fasm, "#Push current %%rdx to stack\n");
				fprintf(fasm, "\tpushq %%rdx\n");
				fprintf(fasm, "\tmovq %%%s, %%rax\n", regStk[top - 1]);
				fprintf(fasm, "\t cqto\n");
				fprintf(fasm, "\tidivq %%r11\n");
				fprintf(fasm, "\tmovq %%rax, %%%s\n", regStk[top - 1]);
				fprintf(fasm, "#Restore %%rdx to stack\n");
				fprintf(fasm, "\tpopq %%rdx\n");
			} else {
				fprintf(fasm, "#Push current %%rdx to stack\n");
				fprintf(fasm, "\tpopq %%rax\n");
				fprintf(fasm, "\tpushq %%rdx\n");
				fprintf(fasm, "\t cqto\n");
				fprintf(fasm, "\tidivq %%r11\n");
				fprintf(fasm, "\tpopq %%rdx\n");
				fprintf(fasm, "\tpushq %%rax\n");
			}
		}
	  }
	  | multiplicative_expr PERCENT primary_expr {
		fprintf(fasm,"\n\t# %%\n");
		if (top <= nregStk) {
			fprintf(fasm, "#Push current %%rdx to stack\n");
			fprintf(fasm, "\tpushq %%rdx\n");
			fprintf(fasm, "\tmovq %%%s, %%rax\n", regStk[top - 2]);
			fprintf(fasm, "\t cqto\n");
			fprintf(fasm, "\tidivq %%%s\n", regStk[top-1]);
			fprintf(fasm, "\tmovq %%rdx, %%%s\n", regStk[top - 2]);
			top--;
			fprintf(fasm, "#Restore %%rdx to stack\n");
			fprintf(fasm, "\tpopq %%rdx\n");
		} else {
			fprintf(fasm, "\tpopq %%r11\n");
			top--;
			if (top <= nregStk) {
				fprintf(fasm, "#Push current %%rdx to stack\n");
				fprintf(fasm, "\tpushq %%rdx\n");
				fprintf(fasm, "\tmovq %%%s, %%rax\n", regStk[top - 1]);
				fprintf(fasm, "\t cqto\n");
				fprintf(fasm, "\tidivq %%r11\n");
				fprintf(fasm, "\tmovq %%rdx, %%%s\n", regStk[top - 1]);
				fprintf(fasm, "#Restore %%rdx to stack\n");
				fprintf(fasm, "\tpopq %%rdx\n");
			} else {
				fprintf(fasm, "\tpopq %%rax\n");
				fprintf(fasm, "#Push current %%rdx to stack\n");
				fprintf(fasm, "\tpushq %%rdx\n");
				fprintf(fasm, "\t cqto\n");
				fprintf(fasm, "\tidivq %%r11\n");
				fprintf(fasm, "\tmovq %%rdx, %%rax\n");
				fprintf(fasm, "\tpopq %%rdx\n");
				fprintf(fasm, "\tpushq %%rax\n");
			}
		}
	  }
	  ;

primary_expr:
	  STRING_CONST {
		  // Add string to string table.
		  // String table will be produced later
		  string_table[nstrings]=$<string_val>1;
		  fprintf(fasm, "\t#top=%d\n", top);
		  fprintf(fasm, "\n\t# push string %s top=%d\n",
			  $<string_val>1, top);
		  if (top < nregStk) {
		  	fprintf(fasm, "\tmovq $string%d, %%%s\n", 
				nstrings, regStk[top]);
			//fprintf(fasm, "\tmovq $%s,%%%s\n", $<string_val>1, regStk[top]);
		  } else {
			//fprintf(fasm, "\tpushq $string%d\n", nstrings);
			fprintf(fasm, "\tpushq $string%d\n", 
				nstrings);
		  }
		  top++;
		  nstrings++;
	  }
          | call
	  | WORD {
		  // Assume it is a global variable
		  // TODO: Implement also local variables
		  char * id = $<string_val>1;
		  int is_local = 1;
		  if (top < nregStk) {
		  	for (int j = 0; j < nglobals; j++) {
				if (!strcmp(id, global_vars_table[j])) {
					fprintf(fasm, "# Moving a global var: %s\n", id);
					fprintf(fasm, "\tmovq %s, %%%s\n", id, regStk[top]);
		  			top++;
					is_local = 0;
				}
		  	}
		  	if (is_local) {
				for (int j = nlocals - 1; j >= 0; j--) {
					if (!strcmp(id, local_vars_table[j])) {
						fprintf(fasm, "# Moving a local var: %s\n", id);
						fprintf(fasm, "\tmovq -%d(%%rbp), %%%s\n", (j + 1) * 8, regStk[top]);
		  				top++;
						break;
					}
		  		}
		  	}
	  	  } else {
			for (int j = 0; j < nglobals; j++) {
				if (!strcmp(id, global_vars_table[j])) {
					fprintf(fasm, "# Moving a global var: %s\n", id);
					//fprintf(fasm, "\tpushq %s\n", id);
					fprintf(fasm, "\tpushq %s\n", id);
		  			top++;
					is_local = 0;
				}
		  	}
		  	if (is_local) {
				for (int j = nlocals - 1; j >= 0; j--) {
					if (!strcmp(id, local_vars_table[j])) {
						fprintf(fasm, "# Moving a local var: %s\n", id);
						//fprintf(fasm, "\tpushq -%d(%%rbp)\n", (j + 1) * 8);
						fprintf(fasm, "\tpushq -%d(%%rbp)\n", (j + 1) * 8);
		  				top++;
						break;
					}
		  		}
		  	}
		  }
	  }
	  | WORD LBRACE expression RBRACE {
		char *vname = $1;
		int local_var = 1;
		int is_charstar = 0;
		for (int j = 0; j < nglobals; j++) {
			if (!strcmp(vname, global_vars_table[j])) {
				fprintf(fasm, "# charstar=%d, gtt[j]=%d\n", CHARSTAR, global_type_table[j]);
				//fprintf(fasm, "\t#Global assignment: %s=%%rbx\n", vname);
				fprintf(fasm, "\tmovq %s, %%rax\n", vname);
				local_var = 0;
				if (global_type_table[j] == CHARSTAR) {
						is_charstar = 1;
						fprintf(fasm, "# %s is char\n", vname);
					}
				break;
			}
		}
		if (local_var) {
			//fprintf(fasm, "\t#Local assignment: %s=%%rbx\n", vname);
			for (int j = nlocals - 1; j >= 0; j--) {
				if (!strcmp(vname, local_vars_table[j])) {
					fprintf(fasm, "\tmovq -%d(%%rbp), %%rax\n", (j + 1) * 8);
					if (local_type_table[j] == CHARSTAR) {
						is_charstar = 1;
						fprintf(fasm, "# %s is char\n", vname);
					}
					fprintf(fasm, "# %s is char, %d, ltt[j] = %d\n", vname, CHARSTAR, local_type_table[j]);
				}
			}
		}
		if (top < nregStk) {
			if (is_charstar) {
				fprintf(fasm, "\tlea (%%rax, %%%s, 1), %%rax\n", regStk[top - 1]);
				fprintf(fasm, "\tmovb (%%rax), %%al\n");
				fprintf(fasm, "\tmovzbq %%al, %%%s\n", regStk[top - 1]);
			} else {
				//fprintf(fasm, "\tshlq $0x3, %%%s\n", regStk[top - 1]);
				//fprintf(fasm, "\taddq %%%s, %%rax\n", regStk[top - 1]);
				fprintf(fasm, "\tlea (%%rax, %%%s, 8), %%rax\n", regStk[top - 1]);
				fprintf(fasm, "\tmovq (%%rax), %%%s\n", regStk[top - 1]);
			}
		} else {
			if (is_charstar) {
				fprintf(fasm, "\tlea (%%rax, %%%s, 1), %%rax\n", regStk[top - 1]);
				fprintf(fasm, "\tmovb (%%rax), %%al\n");
				fprintf(fasm, "\tmovzbq %%al, %%rax\n");
				//fprintf(fasm, "\tpushq %%rax\n");
				fprintf(fasm, "\tpushq %%rax\n");
			} else {
				fprintf(fasm, "\tlea (%%rax, %%%s, 8), %%rax\n", regStk[top - 1]);
				fprintf(fasm, "\tmovq (%%rax), %%rax\n");
				//fprintf(fasm, "\tpushq %%rax\n");
				fprintf(fasm, "\tpushq %%rax\n");
			}
		}
	  }
	  | AMPERSAND WORD {
		char * id = $<string_val>2;
		  int is_local = 1;
		  for (int j = 0; j < nglobals; j++) {
			if (!strcmp(id, global_vars_table[j])) {
				fprintf(fasm, "# Moving addr of a global var: %s\n", id);
				if (top < nregStk) {
					fprintf(fasm, "\tmovq $%s, %%%s\n", id, regStk[top]);
				} else {
					fprintf(fasm, "\tpushq $%s\n", id);
					//fprintf(fasm, "\tpushq $%s\n", id);
				}
		  		top++;
				is_local = 0;
			}
		  }
		  if (is_local) {
			for (int j = nlocals - 1; j >= 0; j--) {
				if (!strcmp(id, local_vars_table[j])) {
					fprintf(fasm, "# Moving addr of a local var: %s\n", id);
					fprintf(fasm, "\tmovq %%rbp, %%rax\n");
					fprintf(fasm, "\tsubq $%d, %%rax\n", (j + 1) * 8);
					if (top < nregStk) {
						fprintf(fasm, "\tmovq %%rax, %%%s\n", regStk[top]);
					} else {
						//fprintf(fasm, "\tpushq %%rax\n");
						fprintf(fasm, "\tpushq %%rax\n");
					}
		  			top++;
					break;
				}
		  	}
		  }
	  }
	  | INTEGER_CONST {
		  fprintf(fasm, "\n\t# push %s\n", $<string_val>1);
		  if (top<nregStk) {
			fprintf(fasm, "\tmovq $%s,%%%s\n", 
				$<string_val>1, regStk[top]);
		  } else {
			fprintf(fasm, "\tmovq $%s,%%rax\n", 
				$<string_val>1);
			//fprintf(fasm, "\t pushq %%rax\n");
			fprintf(fasm, "\t pushq %%rax\n");
		  }
		  top++;

	  }
	  | LPARENT expression RPARENT
	  ;

compound_statement:
	 LCURLY statement_list RCURLY
	 ;

statement_list:
         statement_list statement
	 | /*empty*/
	 ;

local_var: var_type local_var_list SEMICOLON;

local_var_list: WORD {
	char *vname = $1;
	local_type_table[nlocals] = currType;
	local_vars_table[nlocals] = vname;
	//if (currType == LONGSTAR) {
	//	fprintf(fasm, "prefetcht0 -%d(%%rbp)\n", (nlocals + 1) * 8);
	//}
	nlocals++;
		}
        | local_var_list COMA WORD {
			char *vname = $3;
			local_type_table[nlocals] = currType;
			local_vars_table[nlocals] = vname;
			nlocals++;
		}
        ;

switch:
	SWITCH LPARENT expression {
		$<my_nlabel>1 = nlabel;
		nlabel++;
		currOutScope = calloc(30,1);
		sprintf(currOutScope, "out%d", $<my_nlabel>1);
	} RPARENT LCURLY case_list {

	} DEFAULT COLON statement BREAK SEMICOLON {
		fprintf(fasm, "out%d:", $<my_nlabel>1);
		free(currOutScope);
		currOutScope = 0;
	} RCURLY;

case_item:
	CASE expression COLON {
		fprintf(fasm, "\tcmpq %%%s, %%%s\n", regStk[top - 1], regStk[top - 2]);
		top--;
		$<my_nlabel>1 = nlabel;
		nlabel++;
		fprintf(fasm, "\tjne next%d\n", $<my_nlabel>1);
	} statement BREAK SEMICOLON {
		fprintf(fasm, "\tjmp %s\n", currOutScope);
		fprintf(fasm, "next%d:\n", $<my_nlabel>1);
	};

case_list:
	case_item
	| case_list case_item;


statement:
         assignment SEMICOLON
	 | call SEMICOLON { top= 0; /* Reset register stack */ }
	 | switch
	 | local_var
	 | compound_statement
	 | IF LPARENT expression RPARENT {
		$<my_nlabel>1=nlabel;
		nlabel++;
		fprintf(fasm, "# if %d\n",$<my_nlabel>1);
		//fprintf(fasm, "\tcmpq $0x0, %%rbx\n");
		fprintf(fasm, "\ttest %%rbx, %%rbx\n");
		fprintf(fasm, "\tje else%d\n", $<my_nlabel>1);
		top = 0;
	 	}
		statement {
			fprintf(fasm, "\tjmp out%d\n", $<my_nlabel>1);
			fprintf(fasm, "\telse%d:\n", $<my_nlabel>1);
		} else_optional {
			fprintf(fasm, "\tout%d:\n", $<my_nlabel>1);
		}
	 | WHILE LPARENT {
		// act 1
		$<my_nlabel>1=nlabel;
		nlabel++;
		//fprintf(fasm, ".p2align 4,,15\n");
		fprintf(fasm, "while_start_%d:\n", $<my_nlabel>1);
		currScope = calloc(30, 1);
		sprintf(currScope, "while_start_%d", $<my_nlabel>1);
		currOutScope = calloc(30, 1);
		sprintf(currOutScope, "out%d", $<my_nlabel>1);
         }
         expression RPARENT {
		// act2
		fprintf(fasm, "\tcmpq $0, %%rbx\n");
		fprintf(fasm, "\tje out%d\n", $<my_nlabel>1);
		top = 0;
         }
         statement {
		// act3
		fprintf(fasm, "\tjmp while_start_%d\n", $<my_nlabel>1);
		fprintf(fasm, "out%d:\n", $<my_nlabel>1);
		free(currScope);
		free(currOutScope);
		currScope = NULL;
		currOutScope = NULL;
	 }
	 | DO {
		$<my_nlabel>1 = nlabel;
		nlabel++;
		//fprintf(fasm, ".p2align 4,,15\n");
		fprintf(fasm, "\tdowhile%d:\n", $<my_nlabel>1);
		currScope = calloc(30, 1);
		sprintf(currScope, "dowhile%d", $<my_nlabel>1);
		currOutScope = calloc(30, 1);
		sprintf(currOutScope, "out%d", $<my_nlabel>1);
	 } statement WHILE LPARENT expression RPARENT SEMICOLON {
		fprintf(fasm, "\tcmpq $0x0, %%rbx\n");
		fprintf(fasm, "\tjg dowhile%d\n", $<my_nlabel>1);
		fprintf(fasm, "\tout%d:\n", $<my_nlabel>1);
		free(currScope);
		free(currOutScope);
		currScope = NULL;
		currOutScope = NULL;
		top = 0;
	 }
	 | FOR LPARENT assignment SEMICOLON {
		$<my_nlabel>1 = nlabel;
		nlabel++;
		//fprintf(fasm, ".p2align 4,,15\n");
		//for(int i = 0; i < nlocals; i++) {
		//	if (local_type_table[i] == LONGSTAR) {
		//		fprintf(fasm, "prefetcht0 -%d(%%rbp)\n", (i + 1) * 8);
		//	}
		//}
		fprintf(fasm, "\tfor%d:\n", $<my_nlabel>1);
		currScope = calloc(30, 1);
		//sprintf(currScope, "forinc%d", $<my_nlabel>1);
		sprintf(currScope, "forinc%d", $<my_nlabel>1);
		currOutScope = calloc(30, 1);
		sprintf(currOutScope, "out%d", $<my_nlabel>1);
	 } expression
	   SEMICOLON {
		//fprintf(fasm, "\tcmpq $0x0, %%rbx\n");
		fprintf(fasm, "\ttest %%ebx, %%ebx\n");
		top = 0;
		fprintf(fasm, "\tje out%d\n", $<my_nlabel>1);
		//fprintf(fasm, "\tjmp forstart%d\n", $<my_nlabel>1);
		//fprintf(fasm, "\tforinc%d:\n", $<my_nlabel>1);
		fp = fasm;
		char *file = calloc(30, 1);
		sprintf(file, "temp%d.txt", $<my_nlabel>1);
		fasm = fopen(file, "w");
		free(file);
		//fasm = fopen("temp.txt", "w");
		//$<string_val>1 = fasm;
		//fasm = fp;
	   } assignment {
		fclose(fasm);
		fasm = fp;
		//fasm = $<string_val>1;
		//fprintf(fasm, "\tjmp for%d\n", $<my_nlabel>1);
		//fprintf(fasm, "\tforstart%d:\n", $<my_nlabel>1);
	   } RPARENT statement {
		fprintf(fasm, "\t forinc%d:\n", $<my_nlabel>1);
		//fp = fopen("temp.txt", "r");
		char *file = calloc(30, 1);
		sprintf(file, "temp%d.txt", $<my_nlabel>1);
		fp = fopen(file, "r");
		char c = fgetc(fp);
		while (c != EOF) {
			fprintf(fasm, "%c", c);
			c = fgetc(fp);
		}
		fclose(fp);
		remove(file);
		free(file);
		fp = NULL;
		fprintf(fasm, "\tjmp for%d\n", $<my_nlabel>1);
		fprintf(fasm, "\tout%d:\n", $<my_nlabel>1);
		free(currScope);
		free(currOutScope);
		currScope = NULL;
		currOutScope = NULL;
	   }
	 | jump_statement
	 ;

else_optional:
         ELSE statement
	 | /* empty */ 
         ;

jump_statement:
         CONTINUE SEMICOLON {
			fprintf(fasm, "\tjmp %s\n", currScope);
		 }
	 | BREAK SEMICOLON {
		fprintf(fasm, "\tjmp %s\n", currOutScope);
	 }
	 | RETURN expression SEMICOLON {
		 fprintf(fasm, "\tmovq %%rbx, %%rax\n");
		 fprintf(fasm, "# Restore registers\n");
		 fprintf(fasm, "\tpopq %%r15\n");
		 fprintf(fasm, "\tpopq %%r14\n");
		 fprintf(fasm, "\tpopq %%r13\n");
		 fprintf(fasm, "\tpopq %%r10\n");
		 fprintf(fasm, "\tpopq %%rbx\n");
                 fprintf(fasm, "\tpopq %%rbx\n");
		 fprintf(fasm, "# Restore local space\n");
		 fprintf(fasm, "\taddq $%d, %%rsp\n", MAX_LOCALS * 8);
                 fprintf(fasm, "\tleave\n");
		 fprintf(fasm, "\tret\n");
		 top = 0;
	 }
	 ;

%%

void yyset_in (FILE *  in_str );

int
yyerror(const char * s)
{
	fprintf(stderr,"%s:%d: %s\n", input_file, line_number, s);
}


int
main(int argc, char **argv)
{
	printf("-------------WARNING: You need to implement global and local vars ------\n");
	printf("------------- or you may get problems with top------\n");
	
	// Make sure there are enough arguments
	if (argc <2) {
		fprintf(stderr, "Usage: simple file\n");
		exit(1);
	}

	// Get file name
	input_file = strdup(argv[1]);

	int len = strlen(input_file);
	if (len < 2 || input_file[len-2]!='.' || input_file[len-1]!='c') {
		fprintf(stderr, "Error: file extension is not .c\n");
		exit(1);
	}

	// Get assembly file name
	asm_file = strdup(input_file);
	asm_file[len-1]='s';

	// Open file to compile
	FILE * f = fopen(input_file, "r");
	if (f==NULL) {
		fprintf(stderr, "Cannot open file %s\n", input_file);
		perror("fopen");
		exit(1);
	}

	// Create assembly file
	fasm = fopen(asm_file, "w");
	if (fasm==NULL) {
		fprintf(stderr, "Cannot open file %s\n", asm_file);
		perror("fopen");
		exit(1);
	}

	// Uncomment for debugging
	//fasm = stderr;

	// Create compilation file
	// 
	yyset_in(f);
	yyparse();

	// Generate string table
	int i;
	for (i = 0; i<nstrings; i++) {
		fprintf(fasm, "string%d:\n", i);
		fprintf(fasm, "\t.string %s\n\n", string_table[i]);
	}

	fclose(f);
	fclose(fasm);

	return 0;
}