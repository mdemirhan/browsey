// Interface to foldersize.c, the folder size walker.
#ifndef BROWSEY_FOLDERSIZE_H
#define BROWSEY_FOLDERSIZE_H

#include <stddef.h>
#include <stdint.h>

/// Why a folder's totals leave something out (bits of `partial`; 0 when they are complete): something inside
/// changed while it was walked (a sub-folder gone, renamed, or replaced by a file, a link or another folder)…
#define BROWSEY_PARTIAL_CHANGED 1
/// …a sub-folder it has no permission to read, counted as an empty folder…
#define BROWSEY_PARTIAL_NO_ACCESS 2
/// …or a listing that broke part way, or a sub-folder that couldn't be opened for another reason.
#define BROWSEY_PARTIAL_READ_ERROR 4

/// What a folder holds, at any depth.
typedef struct {
    int64_t size_bytes;
    int64_t disk_bytes;
    int64_t file_count;
    int64_t folder_count;
    /// What its totals leave out, anywhere inside it (`BROWSEY_PARTIAL_…`).
    int32_t partial;
} browsey_folder_stats;

/// A folder the walk has finished, with the totals of everything in it. Lists are in the order the
/// folders were finished: a folder comes after the folders inside it.
typedef struct browsey_finished_folder {
    char *path;
    browsey_folder_stats stats;
    struct browsey_finished_folder *next;
} browsey_finished_folder;

typedef struct browsey_folder_walk browsey_folder_walk;

/// Called from a worker thread when the finished list goes from empty to not empty (so once per
/// batch the consumer has not taken yet). It must not call back into the walk except to take.
typedef void (*browsey_folder_walk_notify)(void *context);

/// How a walk ended: valid once `browsey_folder_walk_run` has returned.
typedef struct {
    int64_t size_bytes;
    int64_t disk_bytes;
    int64_t file_count;
    int64_t folder_count;
    /// The disk walked: the walk never leaves it.
    int64_t dev;
    /// What the totals leave out (`BROWSEY_PARTIAL_…`).
    int32_t partial;
    /// 0, or the errno the walk failed with: the folder itself couldn't be opened or listed, was gone or replaced
    /// when the walk ended, or the walk couldn't run (no threads, no memory).
    int errnum;
    /// Set when `browsey_folder_walk_cancel` was called before the walk ended.
    int cancelled;
    /// Set, with `errnum`, when the folder was moved away, removed or replaced while it was walked: the folders
    /// finished inside it are no longer at their paths.
    int root_changed;
} browsey_folder_walk_result;

/// A walk of `root_path`, not started. `background` walks at utility QoS. NULL when out of memory.
browsey_folder_walk *browsey_folder_walk_create(
    const char *root_path, int background, browsey_folder_walk_notify notify, void *context);

/// Walks to the end with four worker threads, blocking until they are done.
void browsey_folder_walk_run(browsey_folder_walk *walk);

/// Stops the walk: every worker checks before each listing. Safe from any thread, before or during the run.
void browsey_folder_walk_cancel(browsey_folder_walk *walk);

/// The folders finished since the last take, oldest first, or NULL. Free with `browsey_finished_folders_free`.
browsey_finished_folder *browsey_folder_walk_take_finished(browsey_folder_walk *walk);

void browsey_finished_folders_free(browsey_finished_folder *head);

/// The disk walked. Set before any folder is finished, so it is safe to read once told of one.
int64_t browsey_folder_walk_dev(const browsey_folder_walk *walk);

browsey_folder_walk_result browsey_folder_walk_get_result(const browsey_folder_walk *walk);

/// A folder whose size is known already, by its path as the disk holds its name: a walk given it counts it with that
/// size instead of walking it (`browsey_folder_walk_set_known`).
typedef struct {
    const char *path;
    browsey_folder_stats stats;
    /// The disk it was measured on: a walk takes only sizes of the disk it walks.
    int64_t dev;
} browsey_known_folder;

/// Gives the walk the sizes it takes instead of walking those folders, copied. Before the run. Returns 0, or ENOMEM.
int browsey_folder_walk_set_known(browsey_folder_walk *walk, const browsey_known_folder *known, size_t count);

/// Whether the walk took known folder `index` (as given to `browsey_folder_walk_set_known`) instead of walking it. Once
/// the run has returned.
int browsey_folder_walk_known_used(const browsey_folder_walk *walk, size_t index);

/// Frees the walk and what it still holds. Not while it runs.
void browsey_folder_walk_destroy(browsey_folder_walk *walk);

/// Called with a queued sub-folder's path just before a walk opens it.
typedef void (*browsey_folder_walk_open_hook)(const char *path);

/// For tests: `hook` is called before every walk opens each queued sub-folder (NULL for none), so a test can change the
/// folder at that moment.
void browsey_folder_walk_set_open_hook(browsey_folder_walk_open_hook hook);

typedef enum { BROWSEY_ITEM_OTHER = 0, BROWSEY_ITEM_FILE = 1, BROWSEY_ITEM_FOLDER = 2 } browsey_item_kind;

typedef struct {
    browsey_item_kind kind;
    int64_t size_bytes;
    int64_t disk_bytes;
    int64_t dev;
} browsey_item_size;

/// One item as the walk counts it inside its folder. Returns 0, or the errno.
int browsey_item_size_of(const char *path, browsey_item_size *out);

#endif
