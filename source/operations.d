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
  Delete, InitRepos, Listup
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

  int allops_result = 0;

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

      int result = rac.packagesInstall(packages).code;
      if (result != 0) allops_result = result;
    } else if (op.type == OperationType.Delete) {
      if (!isRoot() && root == "/") {
        log.error("Must be root to delete packages in system dirs");
        return 13;
      }

      int result = rac.packagesDelete(op.selections).code;
      if (result != 0) allops_result = result;
    } else if (op.type == OperationType.InitRepos) {
      if (!isRoot() && root == "/") {
        log.error("Must be root to add repos");
        return 13;
      }

      int result = rac.initRepos(op.selections[0]).code;
      if (result != 0) allops_result = result;
    } else if (op.type == OperationType.Listup) {
      if (!isRoot() && root == "/") {
        log.error("Must be root to update the packagelist");
        return 13;
      }

      int result = rac.updateList().code;
      if (result != 0) allops_result = result;
    }
  }

  return allops_result;
}
