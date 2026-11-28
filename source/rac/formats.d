module rac.formats;
import std.json;
import semver;
import rac;

class PackageInfo {
  public this(LogFunctions loggers, string packageFileName) {
    this.loggers = loggers;
    this.packageFileName = packageFileName;
  }

  private LogFunctions loggers;
  private string packageFileName;

  // Required fields
  public string packageName;
  public SemVer packageVersion;
  public string packageLicense;

  // Optional fields
  public string[string] packageAuthors;
  public string packageDescription;
  public string[] packageNotes;

  public this(JSONValue manifest) {
    // Required fields
    try {
      this.packageName = manifest["package"].get!string;
      this.packageVersion = SemVer(manifest["version"].get!string);
      this.packageLicense = manifest["license"].get!string;
    } catch (JSONException e) {
      loggers.error("Incomplete or incorrect Car manifest in " ~ packageFileName ~ ".");
      loggers.verbose("Found while parsing required fields; " ~ e.msg);
    }

    // Optional fields
    try {

    } catch (JSONException) { /* no need to show error */ }
  }
}
