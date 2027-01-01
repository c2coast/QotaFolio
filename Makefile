.PHONY: check proofs test touched

# The house rules, in a few seconds. Each breach prints as file:line and the fix.
check:
	@node --test --test-reporter=./checks/reporter.mjs checks/*.test.mjs

# What a change calls for beyond make check: each row of checks/proofs.json that names a path this branch changes
# from main.
proofs:
	@node checks/proofs.mjs

# The tests that this branch's change reads: groups of Swift tests, the start of tools, the board. `tools/test <path> ...`
# runs those of other paths, and `tools/test <group>` one group alone. checks/groups.mjs says what a path asks, and why.
touched:
	@tools/test

# Every test: each group of Swift tests, side by side and with no host application, so nothing opens on screen, then each tool
# started twice and the board in a built qota. The head of tools/test.mjs says how a verdict is read.
test:
	@tools/test --all
