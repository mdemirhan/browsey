// Reads a folder with getattrlistbulk(2), the call the folder-size walk uses, asking for what a listing
// shows besides the name.
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdlib.h>
#include <string.h>
#include <sys/attr.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/vnode.h>
#include <unistd.h>

#include "CBrowsey.h"
#include "cbrowsey_internal.h"

#define BULK_BUFFER_SIZE (256 * 1024)
#define BROWSEY_DIR_NOFOLLOW_FLAGS (O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)

int browsey_open_dir_nofollow(const char *path) {
    if (strlen(path) < PATH_MAX) {
        return open(path, BROWSEY_DIR_NOFOLLOW_FLAGS);
    }
    int at = AT_FDCWD;
    const char *rest = path;
    while (strlen(rest) >= PATH_MAX) {
        const char *cut = rest + PATH_MAX - 1;
        while (cut > rest && *cut != '/') {
            cut--;
        }
        if (cut == rest) {
            if (at != AT_FDCWD) {
                close(at);
            }
            errno = ENAMETOOLONG;
            return -1;
        }
        char part[PATH_MAX];
        size_t part_length = (size_t)(cut - rest);
        memcpy(part, rest, part_length);
        part[part_length] = '\0';
        int fd = openat(at, part, BROWSEY_DIR_NOFOLLOW_FLAGS);
        int saved = errno;
        if (at != AT_FDCWD) {
            close(at);
        }
        if (fd < 0) {
            errno = saved;
            return -1;
        }
        at = fd;
        rest = cut + 1;
        while (*rest == '/') {
            rest++;
        }
    }
    if (*rest == '\0') {
        if (at != AT_FDCWD) {
            return at;
        }
        errno = ENOENT;
        return -1;
    }
    int fd = openat(at, rest, BROWSEY_DIR_NOFOLLOW_FLAGS);
    int saved = errno;
    if (at != AT_FDCWD) {
        close(at);
    }
    errno = saved;
    return fd;
}

static int grow_entries(BrowseyDirListing *listing, size_t *capacity) {
    if (listing->count < *capacity) {
        return 0;
    }
    if (*capacity > SIZE_MAX / 2 / sizeof(BrowseyDirEntry)) {
        return ENOMEM;
    }
    size_t next = *capacity == 0 ? 256 : *capacity * 2;
    BrowseyDirEntry *entries = realloc(listing->entries, next * sizeof(BrowseyDirEntry));
    if (!entries) {
        return ENOMEM;
    }
    listing->entries = entries;
    *capacity = next;
    return 0;
}

static int grow_names(BrowseyDirListing *listing, size_t *capacity, size_t needed) {
    if (needed > SIZE_MAX - listing->names_length) {
        return ENOMEM;
    }
    size_t required = listing->names_length + needed;
    if (required <= *capacity) {
        return 0;
    }
    size_t next = *capacity == 0 ? 8192 : *capacity;
    while (next < required) {
        if (next > SIZE_MAX / 2) {
            next = required;
            break;
        }
        next *= 2;
    }
    char *names = realloc(listing->names, next);
    if (!names) {
        return ENOMEM;
    }
    listing->names = names;
    *capacity = next;
    return 0;
}

// APFS and HFS+ keep a folder's count with the folder, so reading it doesn't look inside. Other disks may have to,
// or may not answer.
static int stores_folder_counts(int fd) {
    struct statfs disk;
    return fstatfs(fd, &disk) == 0 && (strcmp(disk.f_fstypename, "apfs") == 0 || strcmp(disk.f_fstypename, "hfs") == 0);
}

int browsey_listing_respells_names(int fd) {
    struct statfs disk;
    return fstatfs(fd, &disk) == 0 &&
           (strcmp(disk.f_fstypename, "msdos") == 0 || strcmp(disk.f_fstypename, "exfat") == 0);
}

int browsey_held_name(int fd, const char *name, char *held, size_t size) {
    struct stat folder;
    if (fstat(fd, &folder) != 0) {
        return errno;
    }
    return browsey_held_name_on(fd, folder.st_dev, name, held, size);
}

int browsey_held_name_on(int fd, dev_t device, const char *name, char *held, size_t size) {
    struct attrlist request;
    memset(&request, 0, sizeof(request));
    request.bitmapcount = ATTR_BIT_MAP_COUNT;
    request.commonattr = ATTR_CMN_NAME | ATTR_CMN_DEVID;
    struct {
        uint32_t length;
        attrreference_t name;
        dev_t device;
        char bytes[BROWSEY_HELD_NAME_SIZE];
    } __attribute__((aligned(4), packed)) reply;
    memset(&reply, 0, sizeof(reply));
    if (getattrlistat(fd, name, &request, &reply, sizeof(reply), FSOPT_NOFOLLOW) != 0) {
        return errno;
    }
    // Another disk mounted on the folder is named after the disk, not as the folder lists it.
    if (reply.device != device) {
        return EXDEV;
    }
    const char *found = (const char *)&reply.name + reply.name.attr_dataoffset;
    size_t length = reply.name.attr_length; // with its NUL
    if (length < 2 || length > size || found < reply.bytes || found + length > (const char *)&reply + sizeof(reply) ||
        found[length - 1] != '\0') {
        return ERANGE;
    }
    memcpy(held, found, length);
    return 0;
}

int browsey_name_has_accent_bytes(const char *name, size_t length) {
    for (size_t index = 0; index < length; index++) {
        if ((unsigned char)name[index] >= 0x80) {
            return 1;
        }
    }
    return 0;
}

int browsey_read_directory(const char *path, unsigned int attributes, BrowseyDirListing *listing) {
    memset(listing, 0, sizeof(*listing));
    int fd = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (fd < 0) {
        return errno;
    }
    char *buffer = malloc(BULK_BUFFER_SIZE);
    if (!buffer) {
        close(fd);
        return ENOMEM;
    }
    struct attrlist request;
    memset(&request, 0, sizeof(request));
    request.bitmapcount = ATTR_BIT_MAP_COUNT;
    request.commonattr = ATTR_CMN_RETURNED_ATTRS | ATTR_CMN_NAME | ATTR_CMN_ERROR | ATTR_CMN_OBJTYPE;
    if (attributes & BROWSEY_READ_CREATED) {
        request.commonattr |= ATTR_CMN_CRTIME;
    }
    if (attributes & BROWSEY_READ_MODIFIED) {
        request.commonattr |= ATTR_CMN_MODTIME;
    }
    if (attributes & BROWSEY_READ_MODE) {
        request.commonattr |= ATTR_CMN_ACCESSMASK;
    }
    if (attributes & BROWSEY_READ_FINDER_INFO) {
        request.commonattr |= ATTR_CMN_FNDRINFO;
    }
    if (attributes & BROWSEY_READ_HIDDEN_FLAG) {
        request.commonattr |= ATTR_CMN_FLAGS;
    }
    if (attributes & BROWSEY_READ_ADDED) {
        request.commonattr |= ATTR_CMN_ADDEDTIME;
    }
    if (attributes & BROWSEY_READ_SIZE) {
        request.fileattr = ATTR_FILE_DATALENGTH;
    }
    if ((attributes & BROWSEY_READ_EMPTY_FOLDERS) && stores_folder_counts(fd)) {
        request.dirattr = ATTR_DIR_ENTRYCOUNT;
    }

    // Asked once for the folder: on a disk that lists names otherwise than it answers to them, its device.
    struct stat folder;
    int respells = browsey_listing_respells_names(fd) && fstat(fd, &folder) == 0;
    char held[BROWSEY_HELD_NAME_SIZE];
    size_t entry_capacity = 0;
    size_t name_capacity = 0;
    int result = 0;
    for (;;) {
        // No FSOPT_PACK_INVAL_ATTRS: an attribute the disk doesn't have is left out of the record, so the returned
        // attributes say exactly what is packed. With it, a slot stays for what the returned bits leave out (devfs has
        // no creation times).
        int count = getattrlistbulk(fd, &request, buffer, BULK_BUFFER_SIZE, 0);
        if (count < 0) {
            result = errno;
            break;
        }
        if (count == 0) {
            break;
        }
        const char *buffer_end = buffer + BULK_BUFFER_SIZE;
        const char *cursor = buffer;
        for (int index = 0; index < count; index++) {
            uint32_t record_length = 0;
            if ((size_t)(buffer_end - cursor) < sizeof(record_length)) {
                result = EIO;
                goto done;
            }
            memcpy(&record_length, cursor, sizeof(record_length));
            if (record_length < sizeof(uint32_t) + sizeof(attribute_set_t) ||
                record_length > (size_t)(buffer_end - cursor)) {
                result = EIO;
                goto done;
            }
            const char *record_end = cursor + record_length;
            const char *field = cursor + sizeof(uint32_t);
            cursor = record_end;

            attribute_set_t returned;
            if (!browsey_bulk_read(&field, record_end, &returned, sizeof(returned))) {
                result = EIO;
                goto done;
            }
            // An entry the disk could not describe carries an error, packed first.
            if (returned.commonattr & ATTR_CMN_ERROR) {
                uint32_t error = 0;
                if (!browsey_bulk_read(&field, record_end, &error, sizeof(error))) {
                    result = EIO;
                    goto done;
                }
                if (error != 0) {
                    continue;
                }
            }
            if (!(returned.commonattr & ATTR_CMN_NAME)) {
                continue;
            }
            const char *name = NULL;
            uint32_t length = 0;
            if (!browsey_bulk_read_name(&field, record_end, &name, &length)) {
                result = EIO;
                goto done;
            }
            if (length == 0 || (length == 1 && name[0] == '.') || (length == 2 && name[0] == '.' && name[1] == '.')) {
                continue;
            }

            BrowseyDirEntry entry;
            memset(&entry, 0, sizeof(entry));
            if (returned.commonattr & ATTR_CMN_OBJTYPE) {
                fsobj_type_t type = 0;
                if (!browsey_bulk_read(&field, record_end, &type, sizeof(type))) {
                    result = EIO;
                    goto done;
                }
                entry.type = type == VDIR ? BROWSEY_ENTRY_DIRECTORY
                             : type == VREG ? BROWSEY_ENTRY_FILE
                             : type == VLNK ? BROWSEY_ENTRY_SYMLINK
                                            : BROWSEY_ENTRY_OTHER;
            }
            if (returned.commonattr & ATTR_CMN_CRTIME) {
                struct timespec time;
                if (!browsey_bulk_read(&field, record_end, &time, sizeof(time))) {
                    result = EIO;
                    goto done;
                }
                entry.crtime_sec = time.tv_sec;
                entry.crtime_nsec = (int32_t)time.tv_nsec;
                entry.crtime_valid = 1;
            }
            if (returned.commonattr & ATTR_CMN_MODTIME) {
                struct timespec time;
                if (!browsey_bulk_read(&field, record_end, &time, sizeof(time))) {
                    result = EIO;
                    goto done;
                }
                entry.mtime_sec = time.tv_sec;
                entry.mtime_nsec = (int32_t)time.tv_nsec;
                entry.mtime_valid = 1;
            }
            if (returned.commonattr & ATTR_CMN_FNDRINFO) {
                // Bytes 8 and 9 of Finder's information are its flags: kIsAlias is 0x8000, kHasBundle 0x2000 (a
                // folder shown as one item), kHasCustomIcon 0x0400, the label 0x000E.
                uint8_t finder[32];
                if (!browsey_bulk_read(&field, record_end, finder, sizeof(finder))) {
                    result = EIO;
                    goto done;
                }
                entry.is_alias = (finder[8] & 0x80) != 0;
                entry.has_bundle_bit = (finder[8] & 0x20) != 0;
                entry.has_custom_icon = (finder[8] & 0x04) != 0;
                entry.finder_label = (finder[9] >> 1) & 0x07;
            }
            if (returned.commonattr & ATTR_CMN_ACCESSMASK) {
                uint32_t mode = 0;
                if (!browsey_bulk_read(&field, record_end, &mode, sizeof(mode))) {
                    result = EIO;
                    goto done;
                }
                entry.mode = mode;
                entry.mode_valid = 1;
            }
            if (returned.commonattr & ATTR_CMN_FLAGS) {
                uint32_t flags = 0;
                if (!browsey_bulk_read(&field, record_end, &flags, sizeof(flags))) {
                    result = EIO;
                    goto done;
                }
                entry.has_hidden_flag = (flags & UF_HIDDEN) != 0;
            }
            // After the flags: attributes are packed in the order of their bits.
            if (returned.commonattr & ATTR_CMN_ADDEDTIME) {
                struct timespec time;
                if (!browsey_bulk_read(&field, record_end, &time, sizeof(time))) {
                    result = EIO;
                    goto done;
                }
                entry.added_sec = time.tv_sec;
                entry.added_nsec = (int32_t)time.tv_nsec;
                entry.added_valid = 1;
            }
            if (returned.dirattr & ATTR_DIR_ENTRYCOUNT) {
                uint32_t child_count = 0;
                if (!browsey_bulk_read(&field, record_end, &child_count, sizeof(child_count))) {
                    result = EIO;
                    goto done;
                }
                entry.is_empty_folder = child_count == 0;
            }
            if (entry.type != BROWSEY_ENTRY_DIRECTORY && (returned.fileattr & ATTR_FILE_DATALENGTH)) {
                off_t size = 0;
                if (!browsey_bulk_read(&field, record_end, &size, sizeof(size))) {
                    result = EIO;
                    goto done;
                }
                entry.size = size;
                entry.size_valid = 1;
            }

            // The name the disk holds for the item, which is how every other call names it.
            if (respells && browsey_name_has_accent_bytes(name, length) &&
                browsey_held_name_on(fd, folder.st_dev, name, held, sizeof(held)) == 0) {
                name = held;
                length = (uint32_t)strlen(held);
            }
            if ((result = grow_entries(listing, &entry_capacity)) != 0 ||
                (result = grow_names(listing, &name_capacity, length)) != 0) {
                goto done;
            }
            entry.name_offset = (uint32_t)listing->names_length;
            entry.name_length = length;
            memcpy(listing->names + listing->names_length, name, length);
            listing->names_length += length;
            listing->entries[listing->count++] = entry;
        }
    }
done:
    free(buffer);
    close(fd);
    if (result != 0) {
        browsey_free_listing(listing);
    }
    return result;
}

void browsey_free_listing(BrowseyDirListing *listing) {
    free(listing->entries);
    free(listing->names);
    memset(listing, 0, sizeof(*listing));
}

int browsey_added_time(const char *path, int64_t *seconds, int32_t *nanoseconds) {
    struct attrlist request;
    memset(&request, 0, sizeof(request));
    request.bitmapcount = ATTR_BIT_MAP_COUNT;
    request.commonattr = ATTR_CMN_RETURNED_ATTRS | ATTR_CMN_ADDEDTIME;
    struct {
        uint32_t length;
        attribute_set_t returned;
        struct timespec added;
    } __attribute__((aligned(4), packed)) reply;
    memset(&reply, 0, sizeof(reply));
    if (getattrlist(path, &request, &reply, sizeof(reply), FSOPT_NOFOLLOW) != 0) {
        return errno;
    }
    if (!(reply.returned.commonattr & ATTR_CMN_ADDEDTIME)) {
        return ENOATTR;
    }
    *seconds = reply.added.tv_sec;
    *nanoseconds = (int32_t)reply.added.tv_nsec;
    return 0;
}

int browsey_has_alias_flag(const char *path) {
    struct attrlist request;
    memset(&request, 0, sizeof(request));
    request.bitmapcount = ATTR_BIT_MAP_COUNT;
    request.commonattr = ATTR_CMN_RETURNED_ATTRS | ATTR_CMN_OBJTYPE | ATTR_CMN_FNDRINFO;
    struct {
        uint32_t length;
        attribute_set_t returned;
        fsobj_type_t type;
        uint8_t finder[32];
    } __attribute__((aligned(4), packed)) reply;
    memset(&reply, 0, sizeof(reply));
    if (getattrlist(path, &request, &reply, sizeof(reply), FSOPT_NOFOLLOW) != 0) return -1;
    if (!(reply.returned.commonattr & ATTR_CMN_OBJTYPE)) return -1;
    if (reply.type == VLNK) return 0;
    /* Asked of one item, the system reads Finder's information as an attribute, the same on every disk (from the
       AppleDouble file where the disk keeps none itself): left out, the item has none, and so no flags. */
    if (!(reply.returned.commonattr & ATTR_CMN_FNDRINFO)) return 0;
    /* Bytes 8 and 9 of Finder's information are its flags; kIsAlias is 0x8000. */
    return (reply.finder[8] & 0x80) != 0;
}
