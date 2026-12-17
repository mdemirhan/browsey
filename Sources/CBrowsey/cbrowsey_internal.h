#ifndef CBROWSEY_INTERNAL_H
#define CBROWSEY_INTERNAL_H

#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <sys/attr.h>

/// Opens the directory at `path` without following a trailing link and with O_CLOEXEC.
/// A path at or past PATH_MAX is walked a chunk at a time via openat(2) so deep folders stay reachable.
int browsey_open_dir_nofollow(const char *path);

/// Alignment-safe, bounds-checked read of `size` bytes from a getattrlistbulk(2) record.
static inline int browsey_bulk_read(const char **cursor, const char *end, void *dst, size_t size) {
    if ((size_t)(end - *cursor) < size) {
        return 0;
    }
    memcpy(dst, *cursor, size);
    *cursor += size;
    return 1;
}

/// Reads an ATTR_CMN_NAME attrreference_t and validates that its NUL-terminated bytes lie within `record_end`.
/// Sets `*out_length` to the byte length without the terminating NUL (0 if `attr_length` was 0).
static inline int browsey_bulk_read_name(
    const char **cursor, const char *record_end, const char **out_name, uint32_t *out_length
) {
    const char *ref_start = *cursor;
    attrreference_t ref;
    if (!browsey_bulk_read(cursor, record_end, &ref, sizeof(ref))) {
        return 0;
    }
    if (ref.attr_dataoffset < 0 || (size_t)ref.attr_dataoffset > (size_t)(record_end - ref_start)) {
        return 0;
    }
    const char *name = ref_start + ref.attr_dataoffset;
    if (ref.attr_length == 0) {
        *out_name = "";
        *out_length = 0;
        return 1;
    }
    if ((size_t)ref.attr_length > (size_t)(record_end - name) || name[ref.attr_length - 1] != '\0') {
        return 0;
    }
    *out_name = name;
    *out_length = ref.attr_length - 1;
    return 1;
}

#endif
