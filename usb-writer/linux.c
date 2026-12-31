// SPDX-License-Identifier: GPL-3.0-or-later
#include <glib.h>
#include <sys/ioctl.h>
#include <linux/fs.h>
#include <sys/stat.h>
#include <unistd.h>
#include <fcntl.h>

// Device names and major/minor numbers can be re-used while polkit is open.
// Check the kernel's disk sequence on the actual descriptor before writing.
gboolean writer_matches_fd(int fd, guint64 number, guint64 sequence, guint64 size)
{
    struct stat st;
    guint64 actual = 0, capacity = 0;
    return sequence && fstat(fd, &st) == 0 && S_ISBLK(st.st_mode) &&
           st.st_rdev == number && ioctl(fd, BLKGETDISKSEQ, &actual) == 0 &&
           sequence == actual && ioctl(fd, BLKGETSIZE64, &capacity) == 0 &&
           capacity == size;
}
