.PHONY: check proofs test

# The house rules, in a few seconds. Each breach prints as file:line and the fix.
check:
	@node --test --test-reporter=./checks/reporter.mjs checks/*.test.mjs

# What a change calls for beyond make check: each row of checks/proofs.json that names a path this branch changes
# from main.
proofs:
	@node checks/proofs.mjs

# The Swift tests: the app scheme's test action, which runs KitTests, GraphTests, AppTests, HubTests, HealthTests, DeckHostTests, DeckProofTests, ITerm2Tests, PanesTests, DeckWindowTests, DeckPanelTests and DeckHolderTests with no host
# application, so nothing opens on screen. Unsigned, into .build/, which git ignores. It prints each
# test's line, and under each issue the words it was recorded with; the whole log is .build/test.log. An error is
# a line that starts with error: or has it after a colon, as the compiler and xcodebuild write it, so WebKit's own
# log lines in the host's tests, which say "had an error:" and ", error:", stay in the log.
# Then tools/tests/test-start.sh starts each tool twice, the second time after a build of forecast alone, and prints a
# line for each start: it builds the Release tools, which the app scheme's Debug build does not, when a source of them
# is newer.
test:
	@xcodegen generate --no-env --quiet --spec project.yml --project . --project-root .
	@mkdir -p .build; xcodebuild test -project QotaFolio.xcodeproj -scheme QotaFolio \
	  -destination "platform=macOS,arch=$$(uname -m)" -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO \
	  > .build/test.log 2>&1; status=$$?; \
	  grep -E '(✔|✘) Test |recorded an issue|recorded a warning|^↳|Test run with|(^|: )error:' .build/test.log | grep -vE '^↳ (Testing Library Version|Target Platform):'; \
	  if [ $$status -ne 0 ]; then echo "test: fail. The whole log is .build/test.log."; exit $$status; fi; \
	  tools/tests/test-start.sh && tools/tests/test-board.sh && echo "test: pass" || { echo "test: fail. See the ✘ lines above."; exit 1; }
