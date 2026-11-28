module rac;
import rac.install;

enum PackageInstallType {
  Local, Remote
}

struct RacResult {
  // i think this will later be expanded to a bigger struct
  // so it just has this for now i guess idk its useless af
  int code = 0;
}

struct LogFunctions {
  void function(string) verbose;
  void function(string) error;
  void function(string) info;
  void function(string) warn;
  void function(string) done;
  void function(string) ok;
}

class Rac {
  public this(
    void function(string) verbose,
    void function(string) error,
    void function(string) info,
    void function(string) warn,
    void function(string) done,
    void function(string) ok,
    string root = "/",
    string configDir = "/etc/car"
  ) {
    loggers.verbose = verbose;
    loggers.error = error;
    loggers.info = info;
    loggers.warn = warn;
    loggers.done = done;
    loggers.ok = ok;

    this.root = root;
    this.configDir = configDir;
  }

  private LogFunctions loggers;
  private string root;
  private string configDir;

  public void updateRootDir(string root) {
    this.root = root;
    this.configDir = root ~ configDir;
  }

  public RacResult packagesInstall(PackageInstallType[string] packages) {
    RacResult result;

    foreach (pkg, type; packages) {
      if (type == PackageInstallType.Local) {
        if (installPackageFromFile(pkg, loggers) != 0) {
          loggers.error("Failed to install " ~ pkg);
        }
      } else if (type == PackageInstallType.Remote) {}
    }

    result.code = 0;
    return result;
  }
}
