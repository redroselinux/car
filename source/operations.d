module operations;
import rac;
import rac.install;
import log;

/// An operation to be called from Rac.
struct Operation {
  OperationType type;
  string[] selections;
}

enum OperationType {
  InstallLocal
}

/// Check wheter user is root.
bool isRoot() {
  import core.sys.posix.unistd : geteuid;
  return geteuid() == 0;
}

/**
 * Run all operations in an Operation[].
 *
 * Returns:
 *   Unix exit code
 */
int runOperations(Operation[] ops, string root) {
  Rac rac = new Rac(
    &log.verbose, &log.error, &log.info, &log.warn, &log.done, &log.ok, root, root ~ "/etc/car"
  );

  foreach (op; ops) {
    if (op.type == OperationType.InstallLocal) {
      if (!isRoot() && root == "/") {
        log.error("Must be root to install packages in system dirs");
        return 13;
      }

      PackageInstallType[string] packages;
      foreach (path; op.selections) {
        packages[path] = PackageInstallType.Local;
      }
      rac.packagesInstall(packages);
    }
  }

  return 0;
}
