// Interface to copyfile.c, the copyfile(3) calls of the write engine.
#ifndef BROWSEY_COPYFILE_H
#define BROWSEY_COPYFILE_H

#include <stdint.h>

/// The stop flag of one copy and the bytes of data it has copied so far, shared between the thread
/// that runs the copy and the threads that stop it or read its progress.
typedef struct browsey_copy_control browsey_copy_control;

/// A cleared control; NULL when out of memory. Free it with browsey_copy_control_free once the copy returned.
browsey_copy_control *browsey_copy_control_create(void);
void browsey_copy_control_free(browsey_copy_control *control);

/// Asks the copy to stop: it quits at its next chunk of data with ECANCELED, or doesn't start.
void browsey_copy_control_stop(browsey_copy_control *control);
int browsey_copy_control_is_stopped(const browsey_copy_control *control);

/// The bytes of the file's data copied so far (COPYFILE_STATE_COPIED), 0 for a clone.
int64_t browsey_copy_control_copied(const browsey_copy_control *control);

/// What copyfile reported to the copy that used this control: each step that failed (its number, the extended
/// attribute's name, the errno, and whether it was skipped), then what copyfile returned and what the copy returns.
/// Read once the copy returned. Empty in a release build, which keeps no trace.
const char *browsey_copy_control_trace(const browsey_copy_control *control);
void browsey_copy_control_set_copied(browsey_copy_control *control, int64_t copied);

/// For a test, in a debug build: the copy that uses this control is stopped as copyfile begins, past the check that
/// keeps a stopped copy from starting, as a Stop pressed in that moment lands. Does nothing in a release build.
void browsey_copy_control_stop_as_copy_begins(browsey_copy_control *control);

/// copyfile(3) with COPYFILE_ALL | CLONE | NOFOLLOW_SRC | EXCL | DATA_SPARSE. Without a
/// control the copy has no status callback and can't be stopped part way. Returns 0, or the errno:
/// ECANCELED when stopped (or stopped before it began), EEXIST when the destination's name is taken (even when a stop
/// came in that moment: nothing there is the copy's), the write's own errno when the resource fork
/// couldn't be written. A failure copyfile gives no errno for is never 0: ENOSPC or EIO as the fork's check says,
/// EIO when the fork is whole.
int browsey_copyfile(const char *source, const char *destination, browsey_copy_control *control);

/// 0 when `source` has no resource fork or `destination` has the same one in full; otherwise the errno a copy that
/// lost it fails with: ENOSPC when the destination's disk hasn't the room for it, EIO otherwise.
int browsey_check_resource_fork(const char *source, const char *destination);

/// copyfile(3) with COPYFILE_METADATA | NOFOLLOW_SRC, a folder's own metadata onto a
/// folder that already exists. Returns 0 or the errno.
int browsey_copy_metadata(const char *source, const char *destination);

/// As `browsey_copy_metadata`, adding COPYFILE_RUN_IN_PLACE: a copy of an app in quarantine runs from where it is put
/// instead of being translocated.
int browsey_copy_metadata_run_in_place(const char *source, const char *destination);

#endif
