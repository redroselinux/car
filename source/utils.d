module utils;

/// Check wheter user is root.
bool isRoot() {
  import core.sys.posix.unistd : geteuid;
  return geteuid() == 0;
}