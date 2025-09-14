	.data
	.comm i, 8 # i is is a 0
	.text
.globl main
.p2align 4,,15
main:
	# Save Frame pointer
	pushq %rbp
	movq %rsp,%rbp
# Space for locals
	subq $800, %rsp
# Save registers. 
# Push one extra to align stack to 16bytes
	pushq %rbx
	pushq %rbx
	pushq %r10
	pushq %r13
	pushq %r14
	pushq %r15

	# push 10
	movq $10,%rbx
	#Global assignment: i=%rbx
	movq %rbx, i
while_start_0:
# Moving a global var: i
	movq i, %rbx

	# push 0
	movq $0,%r10
# %rbx > %r10
	movq $0x1, %rax
	cmpq %r10, %rbx
	cmovg %rax, %rbx
	movq $0x0, %rax
	cmovle %rax, %rbx
	cmpq $0, %rbx
	je out0
	#top=0

	# push string "Hello World %d\n" top=0
	movq $string0, %rbx
# Moving a global var: i
	movq i, %r10
     # func=printf nargs=2
     # Move values from reg stack to reg args
	movq %r10, %rsi
	movq %rbx, %rdi
	movl    $0, %eax
	call printf
	movq %rax, %rbx
# Moving a global var: i
	movq i, %rbx

	# push 1
	movq $1,%r10

	# -
	subq %r10, %rbx
	#Global assignment: i=%rbx
	movq %rbx, i
	jmp while_start_0
out0:
# Restore registers
	popq %r15
	popq %r14
	popq %r13
	popq %r10
	popq %rbx
	popq %rbx
# Restore local space
	addq $800, %rsp
	leave
	ret
string0:
	.string "Hello World %d\n"

