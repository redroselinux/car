module operations;
import rac;
import rac.install;
import log;

struct Operation {
  OperationType type;
  string[] selections;
}

enum OperationType {
  InstallLocal
}

bool isRoot() {
  import core.sys.posix.unistd : geteuid;
  return geteuid() == 0;
}

int runOperations(Operation[] ops) {
  Rac rac = new Rac(
    &log.verbose, &log.error, &log.info, &log.warn, &log.done, &log.ok
  );

  foreach (op; ops) {
    if (op.type == OperationType.InstallLocal) {
      if (!isRoot()) {
        log.error("Must be root to install packages");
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
