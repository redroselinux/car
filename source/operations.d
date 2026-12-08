module operations;
import rac;
import rac.install;
import rac.database;
import rac.repo;
import utils;
import log;

/// An operation to be called from Rac.
struct Operation {
  OperationType type;
  string[] selections;
}

enum OperationType {
  InstallLocal, InstallRemote,
  Delete, InitRepos
}

/**
 * Run all operations in an Operation[].
 *
 * Params:
 *   ops = operations to run
 *   root = root directory of the system
 *   neverInteract = do not show interactive prompts
 *
 * Returns:
 *   Unix exit code
 *
 * See_Also:
 *   Operation
 */
int runOperations(Operation[] ops, string root, bool neverInteract) {
  Rac rac = new Rac(
    &log.verbose, &log.error, &log.info, &log.warn,
    &log.done, &log.ok, &log.ask, root, root ~ "/etc/car", !neverInteract
  );

  int am = 0;

  foreach (op; ops) {
    am++;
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
    } else if (op.type == OperationType.Delete) {
      if (!isRoot() && root == "/") {
        log.error("Must be root to delete packages in system dirs");
        return 13;
      }

      rac.packagesDelete(op.selections);
    } else if (op.type == OperationType.InitRepos) {
      if (!isRoot() && root == "/") {
        log.error("Must be root to add repos");
        return 13;
      }

      rac.initRepos(op.selections[0]);
    }
  }

  return 0;
}
