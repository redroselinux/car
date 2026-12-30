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
  InstallLocal, InstallRemote, ConvertDebInstall,
  Delete, InitRepos, Listup, UpdateSys, InstallAppImage,
  ListRepos, SearchRepoPackages, RepoPackageInfo,
  RepoAdd, RepoRemove, Brake, Release
}

private void rootCheckWrap(string reason, string root) {
  import core.stdc.stdlib : exit;

  // TODO: maybe instead check for perms on that directory??
  if (!isRoot() && root == "/") {
    log.error("Must be root to " ~ reason ~ " in system dirs");
    exit(13);
  }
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
int runOperations(Operation[] ops, string root, string cache, bool neverInteract) {
  Rac rac = new Rac(
    &log.verbose, &log.error, &log.info, &log.warn,
    &log.done, &log.ok, &log.ask, root, "/etc/car", cache, !neverInteract
  );

  int am = 0;

  int allops_result = 0;

  foreach (op; ops) {
    am++;

    if (
      op.type == OperationType.InstallLocal || 
      op.type == OperationType.InstallRemote ||
      op.type == OperationType.ConvertDebInstall ||
      op.type == OperationType.InstallAppImage
    ) {
      "install packages".rootCheckWrap(root);

      PackageInstallType[string] packages;

      // Eminem: But don't let 'em say you ain't beautiful
      // This piece of uhhh:
      PackageInstallType installType = op.type == OperationType.InstallLocal
        ? PackageInstallType.Local
        : (op.type == OperationType.ConvertDebInstall
          ? PackageInstallType.ConvertDebLocal 
          : (op.type == OperationType.InstallAppImage 
            ? PackageInstallType.AppImage 
            : PackageInstallType.Remote));

      foreach (path; op.selections) {
        packages[path] = installType;
      }

      int result = rac.packagesInstall(packages).code;
      if (result != 0) allops_result = result;
    } else if (op.type == OperationType.Delete) {
      "delete packages".rootCheckWrap(root);

      int result = rac.packagesDelete(op.selections).code;
      if (result != 0) allops_result = result;
    } else if (op.type == OperationType.InitRepos) {
      "edit repos".rootCheckWrap(root);

      int result = rac.initRepos(op.selections[0], op.selections[1] == "installer" ? true : false).code;
      if (result != 0) allops_result = result;
    } else if (op.type == OperationType.Listup) {
      "edit repos".rootCheckWrap(root);

      int result = rac.updateList().code;
      if (result != 0) allops_result = result;
    } else if (op.type == OperationType.UpdateSys) {
      "edit repos and update all packages".rootCheckWrap(root);
      
      int result = rac.updateSys().code;
      if (result != 0) allops_result = result;
    } else if (op.type == OperationType.ListRepos) {
      auto repos = rac.db.getRepos();

      foreach (repo; repos) {
        log.info(repo);
      }
    } else if (op.type == OperationType.SearchRepoPackages) {
      auto packages = rac.db.searchForPackages(op.selections[0]);

      foreach (pkg; packages) {
        auto pkgInfo = rac.db.getPackage(pkg);

        log.done("\033[1m" ~ pkg ~ "\033[0m(" ~ pkgInfo.ver ~ ")");
        if (pkgInfo.description.length != 0) log.info(pkgInfo.description);
      }
    } else if (op.type == OperationType.RepoPackageInfo) {
      auto pkg = op.selections[0];
      auto pkgInfo = rac.db.getPackage(pkg);

      if (pkgInfo.pkg.length == 0) {
        log.error(pkg ~ " is not available.");
        allops_result = 1;
        goto end;
      }

      log.done("\033[1m" ~ pkg ~ "\033[0m(" ~ pkgInfo.ver ~ ")");
      if (pkgInfo.description.length != 0) log.info(pkgInfo.description);
      if (pkgInfo.license.length != 0) log.info(pkgInfo.license);
      if (pkgInfo.url.length != 0) log.info("\033[1mdownload\033[0m " ~ pkgInfo.url);
      if (pkgInfo.checksum.length != 0) log.info("\033[1mSHA256\033[0m " ~ pkgInfo.checksum);
    } else if (op.type == OperationType.RepoAdd) {
      auto result = rac.db.writeRepos([op.selections[0]], rac.loggers, false);
      log.ok("Added " ~ op.selections[0]);
      log.info("Run 'car repo listup' to update the packagelist");
      if (!result) allops_result = 1;
    } else if (op.type == OperationType.RepoRemove) {
      auto result = rac.db.removeRepo(op.selections[0]);
      log.ok("Removed " ~ op.selections[0]);
      log.info("Run 'car repo listup' to update the packagelist");
      if (!result) allops_result = 1;
    } else if (op.type == OperationType.Brake) {
      "brake packages".rootCheckWrap(root);

      auto result = rac.brakePkg(op.selections[0]);
      if (result.code != 0) allops_result = 1;
    } else if (op.type == OperationType.Release) {
      "release packages".rootCheckWrap(root);

      auto result = rac.releasePkg(op.selections[0]);
      if (result.code != 0) allops_result = 1;
    }
  }

  goto end;

end:
  return allops_result;
}
