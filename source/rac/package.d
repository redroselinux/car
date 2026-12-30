module rac;
import rac.install;
import rac.database;
import rac.update;
import rac.repo;
import d2sqlite3;
import std.datetime.stopwatch : StopWatch, AutoStart;
import std.conv : to;
import std.file : mkdirRecurse;
import std.string :replace;
import std.path : baseName, buildPath, stripExtension;
import std.algorithm.searching : canFind;

/// Main module for Rac including the main class and some other stuff

/// Package installation types for packagesInstall
enum PackageInstallType {
  Local, Remote, ConvertDebLocal, AppImage
}

struct RacResult {
  // i think this will later be expanded to a bigger struct
  // so it just has this for now i guess idk its useless af
  int code = 0;
}

/// Log functions as error or info to be stored in the Rac class
struct LogFunctions {
  this(
    void function(string) verbose,
    void function(string) error,
    void function(string) info,
    void function(string) warn,
    void function(string) done,
    void function(string) ok,
    string function(string) ask
  ) {
    this.verbose = verbose;
    this.error = error;
    this.info = info;
    this.warn = warn;
    this.done = done;
    this.ask = ask;
    this.ok = ok;
  }

  void function(string) verbose;
  void function(string) error;
  void function(string) info;
  void function(string) warn;
  void function(string) done;
  void function(string) ok;
  string function(string) ask;
}

/// Main class for Rac (car backend)
class Rac {
  public this(
    void function(string) verbose,
    void function(string) error,
    void function(string) info,
    void function(string) warn,
    void function(string) done,
    void function(string) ok,
    string function(string) ask,
    string root,
    string configDir,
    string cacheDir,
    bool interactive
  ) {
    auto initTimer = StopWatch(AutoStart.yes);

    loggers = LogFunctions(verbose, error, info, warn, done, ok, ask);

    this.root = root;
    this.configDirRelative = configDir;
    this.cacheDirRelative = cacheDir;
    this.configDir = root ~ configDirRelative;
    this.cacheDir = cacheDirectoryPath(root, cacheDirRelative);

    initRac();
    initDatabase();

    this.interactive = interactive;

    reloadBrakedPkgs();

    initTimer.stop();
    auto t = (initTimer.peek.total!"usecs" + 50) / 100;
    loggers.ok(
      "Initialized in " ~ to!string(t / 10) ~ "." ~ to!string(t % 10) ~ "ms"
    );
  }

  /// Loggers stored from the constructor.
  public LogFunctions loggers;

  /// Root directory of the system for extracting and basing configDir
  private string root;

  /// Config directory based on root, usually /etc/car
  private string configDir;

  /// Root-independent config directory path.
  private string configDirRelative;

  /// Cache directory based on root, usually /var/cache/car
  private string cacheDir;

  /// Root-independent cache directory path.
  private string cacheDirRelative;

  /// Use interactive elements.
  private bool interactive;

  /// Braked (in common words, pinned) packages
  private string[] brakedPkgs;

  /// Reload braked packages list
  public final void reloadBrakedPkgs() {
    brakedPkgs = db.getBraked();
  }

  private int preOpCall(string pkg) {
    if (brakedPkgs.canFind(pkg)) {
      loggers.error("Package " ~ pkg ~ " is braked.");
      return 1;
    }

    return 0;
  }

  /**
   * Update everything that is based on rootDir and rootDir itself.
   * This includes reinitializing the database.
   *
   * Params:
   *   root = new root directory
   */
  public void updateRootDir(string root) {
    this.root = root;
    this.configDir = root ~ configDirRelative;
    this.cacheDir = cacheDirectoryPath(root, cacheDirRelative);

    initRac();
    initDatabase();
  }

  /// d2sqlite3 database for install records
  public Database db;

  /**
   * Initializes/creates all files/directories required for
   * Rac (Car) to run.
   */
  public final void initRac() {
    mkdirRecurse(configDir);
    mkdirRecurse(cacheDir);
  }

  /** 
   * Ask the user (or automatically select when interactivity is disabled)
   * what repositories to use.
   *
   * Params:
   *   url = link to repos.json
   *   offline = use a file instead of an url
   */
  public RacResult initRepos(string url, bool offline) {
    RacResult result;
    result.code = 0;
    
    if (!db.writeRepos(
      pickRepositories(
        db, interactive, url, loggers, offline
      ), loggers, true
    )) {
      result.code = 1;
    }

    return result;
  }

  /**
   * Initalizes the database with all its required tables
   * to be able to work with functions in rac.database.
   *
   * Notes:
   *   This must be called EVERY time you change rootDir
   *   or configDir.
   */
  public final void initDatabase() {
    string path = configDir ~ "/installs.db";
    db = Database(path);

    db.run(`
      CREATE TABLE IF NOT EXISTS installed_packages (
        name STRING NOT NULL UNIQUE,
        hold BOOL NOT NULL,
        version STRING NOT NULL
      );

      CREATE TABLE IF NOT EXISTS installed_files (
        path STRING NOT NULL,
        package STRING NOT NULL
      );

      CREATE TABLE IF NOT EXISTS package_list (
        package STRING NOT NULL UNIQUE,
        url STRING NOT NULL,
        version STRING NOT NULL,
        description STRING NOT NULL,
        license STRING NOT NULL,
        checksum STRING NOT NULL
      );

      CREATE TABLE IF NOT EXISTS repos (
        url STRING NOT NULL UNIQUE
      );

      CREATE TABLE IF NOT EXISTS brakes (
        name STRING NOT NULL UNIQUE
      );
    `);
  }

  /**
   * Install packages according to their type.
   *
   * Params:
   *   packages = to install, asc array with type and name
   */
  public RacResult packagesInstall(PackageInstallType[string] packages) {
    RacResult result;
    result.code = 0;

    foreach (pkg, type; packages) {
      if (preOpCall(pkg) != 0) {
        result.code = 1;
        return result;
      }

      if (type == PackageInstallType.Local) {
        if (installPackageFromFile(pkg, loggers, db, root, false, "", cacheDirRelative) != 0) {
          loggers.error("Failed to install " ~ pkg);
          result.code = 1;
        }
      } else if (type == PackageInstallType.Remote) {
        if (installRemotePackage(pkg, loggers, db, cacheDirRelative, root)) {
          loggers.error("Failed to install " ~ pkg);
          result.code = 1;
        }
      } else if (type == PackageInstallType.ConvertDebLocal) {
        if (convertFromDpkg(pkg, loggers, root, cacheDirRelative) != 0) {
          loggers.error("Failed to convert " ~ pkg);
          result.code = 1;
          continue;
        }

        string converted = buildPath(cacheDir, pkg.baseName.stripExtension ~ ".car.tar.zst");
        if (installPackageFromFile(converted, loggers, db, root, false, "", cacheDirRelative) != 0) {
          loggers.error("Failed to install converted package " ~ pkg);
          result.code = 1;
        }
      } else if (type == PackageInstallType.AppImage) {
        if (installAppImage(pkg, loggers, root, db) != 0) {
          loggers.error("Failed to install " ~ pkg);
          result.code = 1;
          continue;
        }
      }
    }

    return result;
  }

  /**
   * Delete a group of packages.
   *
   * Params:
   *   packages = to delete
   */
  public RacResult packagesDelete(string[] packages) {
    RacResult result;
    result.code = 0;

    foreach (pkg; packages) {
      if (preOpCall(pkg) != 0) {
        result.code = 1;
        return result;
      }

      if (deleteInstalledPackage(pkg, loggers, db, root) != 0) {
        loggers.error("Failed to delete " ~ pkg);
        result.code = 1;
      }
    }

    return result;
  }

  /// Update the packagelist.
  public RacResult updateList() {
    RacResult result;
    result.code = 0;

    if (!listup(db.getRepos(), db, loggers)) {
      result.code = 1;
    }

    return result;
  }

  // Update the system.
  public RacResult updateSys() {
    RacResult result;
    result.code = updateSystem(db, loggers, root, cacheDirRelative, interactive, brakedPkgs);

    return result;
  }

  public RacResult brakePkg(string name) {
    RacResult result;
    result.code = db.brakePackage(name) ? 0 : 1;

    if (result.code == 0) {
      loggers.ok("Braked " ~ name);
    } else {
      loggers.error("Failed to brake " ~ name);
    }

    reloadBrakedPkgs();

    return result;
  }

  public RacResult releasePkg(string name) {
    RacResult result;
    result.code = db.releasePackage(name) ? 0 : 1;

    if (result.code == 0) {
      loggers.ok("Released " ~ name);
    } else {
      loggers.error("Failed to release " ~ name);
    }

    reloadBrakedPkgs();

    return result;
  }
}
