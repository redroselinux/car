module rac.update;
import std.algorithm.searching : canFind;
import std.string : join, strip;
import rac.database;
import rac.install;
import d2sqlite3;
import rac.repo;
import rac;

/** 
 * Update all car packages.
 *
 * Params:
 *   db = car installs db
 *   loggers = logging funcs
 *   root = system root dir
 *   cacheDir = car cache dir
 *   interactive = allow using loggers.ask()
 *
 * Returns:
 *   0 - success, 1 - failure, 2 - aborted by user 
 */
int updateSystem(
  Database db, 
  ref LogFunctions loggers, 
  string root = "/", 
  string cacheDir = "/var/cache/car",
  bool interactive = true,
  string[] brakedPkgs = []
) {
  // first update repos
  if (!listup(db.getRepos(), db, loggers)) return 1;

  string[] toUpdate;
  foreach (pkg, ver; db.getInstalledPackages()) {
    auto inPackageList = db.getPackage(pkg);
    if (strip(inPackageList.ver) != strip(ver)) {
      if (brakedPkgs.canFind(pkg)) {
        loggers.warn("Skipping " ~ pkg ~ ", package is braked");
        continue;
      }

      toUpdate ~= pkg;
    }
  }

  if (toUpdate.length == 0) {
    loggers.ok("Nothing to update.");
    return 0;
  }

  if (interactive) {
    string res;
    do {
      res = loggers.ask("Update your system?\nPackages: " ~ toUpdate.join(",") ~ "\nConfirm [Y]");
      res = strip(res);
      if (res.length == 0 || res == "Y" || res == "y") break;
      if (res == "N" || res == "n") return 2;
    } while (true);
  }

  foreach (pkg; toUpdate) {
    int res = pkg.installRemotePackage(loggers, db, cacheDir, root, true);
    if (res == 10) {
      return 1;
    } else if (res == 1) {
      loggers.error("Skipping failed package");
    }
  }

  return 0;
}