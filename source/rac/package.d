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

class Rac {
  public string configDir = "/etc/car";

  public this(
    void function(string) verbose,
    void function(string) error,
    void function(string) info,
    void function(string) warn,
    void function(string) done,
    void function(string) ok
  ) {
    this.verbose = verbose;
    this.error = error;
    this.info = info;
    this.warn = warn;
    this.done = done;
    this.ok = ok;
  }

  private void function(string) verbose;
  private void function(string) error;
  private void function(string) info;
  private void function(string) warn;
  private void function(string) done;
  private void function(string) ok;

  public RacResult packagesInstall(PackageInstallType[string] packages) {
    RacResult result;

    foreach (pkg, type; packages) {
      if (type == PackageInstallType.Local) {

      } else if (type == PackageInstallType.Remote) {}
    }

    result.code = 0;
    return result;
  }
}
