// The main run loop held for a whole test process, from before its first test
#ifndef BROWSEY_TEST_MAIN_LOOP_H
#define BROWSEY_TEST_MAIN_LOOP_H

/// Whether the hold is running: the main run loop runs inside a loop of the hold's own.
int browsey_main_loop_held(void);

#endif
