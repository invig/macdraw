/* Reports a 32-byte size for one path while read() returns the real file.
   A fix that stats the path and then reads it again still consumes the whole
   file. File-descriptor fstat is left alone so a single open can see the
   real size. The path is the contents of the file named by
   MACDRAW_SIZE_LIE_FILE, re-read on every call. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static __thread int hook_depth;

static int is_target(const char *pathname) {
    const char *cfg;
    char target[4096];
    ssize_t n;
    int fd;

    if (pathname == NULL || hook_depth != 0) {
        return 0;
    }
    hook_depth++;
    cfg = getenv("MACDRAW_SIZE_LIE_FILE");
    target[0] = '\0';
    if (cfg != NULL) {
        fd = open(cfg, O_RDONLY);
        if (fd >= 0) {
            n = read(fd, target, sizeof(target) - 1);
            if (n < 0) {
                n = 0;
            }
            target[n] = '\0';
            while (n > 0 && (target[n - 1] == '\n' || target[n - 1] == '\r' || target[n - 1] == ' ')) {
                target[--n] = '\0';
            }
            close(fd);
        }
    }
    hook_depth--;
    return target[0] != '\0' && strcmp(pathname, target) == 0;
}

static void shrink(struct stat *buf) {
    if (buf != NULL) {
        buf->st_size = 32;
    }
}

int stat(const char *pathname, struct stat *buf) {
    static int (*real_stat)(const char *, struct stat *) = NULL;
    int rc;
    if (real_stat == NULL) {
        real_stat = dlsym(RTLD_NEXT, "stat");
    }
    rc = real_stat(pathname, buf);
    if (rc == 0 && is_target(pathname)) {
        shrink(buf);
    }
    return rc;
}

int lstat(const char *pathname, struct stat *buf) {
    static int (*real_lstat)(const char *, struct stat *) = NULL;
    int rc;
    if (real_lstat == NULL) {
        real_lstat = dlsym(RTLD_NEXT, "lstat");
    }
    rc = real_lstat(pathname, buf);
    if (rc == 0 && is_target(pathname)) {
        shrink(buf);
    }
    return rc;
}

int fstatat(int dirfd, const char *pathname, struct stat *buf, int flags) {
    static int (*real_fstatat)(int, const char *, struct stat *, int) = NULL;
    int rc;
    if (real_fstatat == NULL) {
        real_fstatat = dlsym(RTLD_NEXT, "fstatat");
    }
    rc = real_fstatat(dirfd, pathname, buf, flags);
    if (rc == 0 && is_target(pathname)) {
        shrink(buf);
    }
    return rc;
}
