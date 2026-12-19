// Offline checks for the Color FX and Beat FX. Run through Tools/fx_selftest.sh,
// which compiles this folder with the effects' sources.

testColorFX()
testBeatFX()
testPerformance()
print(failureCount == 0 ? "ALL PASSED" : "\(failureCount) FAILED")
