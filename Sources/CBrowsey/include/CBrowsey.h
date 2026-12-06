#ifndef CBROWSEY_H
#define CBROWSEY_H

#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>
#include "browsey_archive.h"
#include "browsey_bunzip.h"
#include "browsey_copyfile.h"
#include "browsey_foldersize.h"
#include "browsey_search.h"

/// What an entry of a folder is (the object type getattrlistbulk reports).
typedef enum {
    BROWSEY_ENTRY_OTHER = 0,
    BROWSEY_ENTRY_DIRECTORY = 1,
    BROWSEY_ENTRY_FILE = 2,
    BROWSEY_ENTRY_SYMLINK = 3,
} BrowseyEntryType;

/// One entry of a folder, as `lstat` would describe it. Times are Unix times; what the disk didn't give
/// has `*_valid` 0. `name_offset` and `name_length` locate the UTF-8 name in `BrowseyDirListing.names`.
typedef struct {
    uint32_t name_offset;
    uint32_t name_length;
    int32_t type;
    uint32_t mode;
    int64_t size;
    int64_t mtime_sec;
    int32_t mtime_nsec;
    int32_t mtime_valid;
    int64_t crtime_sec;
    int32_t crtime_nsec;
    int32_t crtime_valid;
    int64_t added_sec;
    int32_t added_nsec;
    int32_t added_valid;
    int32_t mode_valid;
    int32_t size_valid;
    int32_t has_custom_icon;
    int32_t finder_label;
    int32_t is_empty_folder;
    int32_t has_hidden_flag;
    int32_t is_alias;
    int32_t has_bundle_bit;
} BrowseyDirEntry;

typedef struct {
    BrowseyDirEntry *entries;
    size_t count;
    char *names;
    size_t names_length;
} BrowseyDirListing;

/// What a folder read gives besides each entry's name and type; each costs the disk a little more.
enum {
    BROWSEY_READ_MODE = 1,         /* permissions */
    BROWSEY_READ_SIZE = 2,         /* the size of a file (not of a folder) */
    BROWSEY_READ_MODIFIED = 4,     /* the modification time */
    BROWSEY_READ_CREATED = 8,      /* the creation time */
    BROWSEY_READ_FINDER_INFO = 16, /* Finder's custom-icon, alias and package flags and label color */
    BROWSEY_READ_EMPTY_FOLDERS = 32, /* which folders hold nothing, on the disks that store a folder's count (APFS, HFS+) */
    BROWSEY_READ_HIDDEN_FLAG = 64, /* the flag that hides an item whatever its name (UF_HIDDEN) */
    BROWSEY_READ_ADDED = 128,      /* when the item was put in the folder (Date Added), on the disks that keep it */
};

/// Reads a folder with getattrlistbulk(2): every name with its type, and the `attributes` asked for, in a
/// few calls. Returns 0, or an errno. `.` and `..` are left out. Free the result with browsey_free_listing.
int browsey_read_directory(const char *path, unsigned int attributes, BrowseyDirListing *listing);

/// Whether the disk of the open folder `fd` lists a name otherwise than it answers to it. FAT and exFAT list a name
/// with its accents decomposed. Asked about the one item (getattrlist, realpath, what a watch reports) they answer
/// with the spelling it was first looked up or made by since the disk was mounted, whichever that was, and some calls
/// find it only by that spelling (rename on FAT, unlink on exFAT). Whatever reads a folder there asks for each such
/// name with browsey_held_name, so an item has one spelling in the app: the one its disk holds for it.
int browsey_listing_respells_names(int fd);

/// Room for a name and its NUL.
#define BROWSEY_HELD_NAME_SIZE 1024

/// The name the disk holds for the item the open folder `fd` lists as `name`, a link not followed, into `held`
/// (`size` bytes, BROWSEY_HELD_NAME_SIZE is enough). An item not looked up since the disk was mounted is held from then on
/// by the spelling asked for here. Returns 0, or an errno: EXDEV for another disk mounted there, which is named after
/// the disk.
int browsey_held_name(int fd, const char *name, char *held, size_t size);

/// browsey_held_name for a folder whose device (`st_dev`) is known, so many names of one folder are asked without
/// reading it each time.
int browsey_held_name_on(int fd, dev_t device, const char *name, char *held, size_t size);

/// Whether `name` (`length` bytes) has a byte outside ASCII: only such a name can be spelled two ways.
int browsey_name_has_accent_bytes(const char *name, size_t length);

/// When the item at `path` (a link itself, not what it points to) was put in its folder. Returns 0, ENOATTR when the
/// disk doesn't keep it, or an errno.
int browsey_added_time(const char *path, int64_t *seconds, int32_t *nanoseconds);

/// Whether the item at `path` (a link itself, not what it points to) has Finder's alias flag: 1 when it has, 0 when
/// it hasn't (no Finder information at all included) or is a symbolic link, -1 when it can't be read.
int browsey_has_alias_flag(const char *path);
void browsey_free_listing(BrowseyDirListing *listing);

#endif
