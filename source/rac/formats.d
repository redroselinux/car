module rac.formats;
import rac.database;
import std.algorithm : map;
import std.array : array;
import std.array : assocArray;
import std.typecons : tuple;
import std.json;
import semver;
import rac;
import d2sqlite3;
import std.regex : matchFirst, regex;
import std.conv : to;

/// Module for formats such as package information, repo list, etc

class PackageInfo {
  /// Loggers stored from the constructor.
  private LogFunctions loggers;

  /// Car database
  private Database db;

  /**
   * FILE NAME of the package, not the PACKAGE NAME.
   *
   * See_Also:
   *   packageName
   */
  private string packageFileName;

  /// List of files stored in the package
  public string[] installedFiles;

  /**
   * PACKAGE NAME, not the FILE NAME.
   *
   * See_Also:
   *   packageFileName
   */
  public string packageName;

  /// Original version string from the package manifest.
  public string packageVersionString;

  /// Version of the package.
  public SemVer packageVersion;

  /// License of the package.
  public string packageLicense;

  /// Optional package field: Authors of the package.
  public string[string] packageAuthors;

  /// Optional package field: Description of the package.
  public string packageDescription;

  /// Optional package field: Package notes, such as compilation date.
  public string[] packageNotes;

  /// Optional package field: Package dependencies
  public Dependency[] deps;

  /// Optional package field: Command execution
  public string[] commands;

  /// Package is valid.
  public bool isValid = true;

  /**
   * Constructor for PackageInfo.
   *
   * Params:
   *   manifest = the /car.json manifest file, parsed via std.json.parseJSON()
   *   files = files extracted during the installation (turns into this.installedFiles).
   *
   * Notes:
   *   It is possible to alter the variables such as installedFiles after the
   *   constructor is called, so if you need to do this, it is possible.
   *
   * Examples:
   * ---
   * // (completely made up scenario and funcs)
   * auto pkg = new PackageInfo(parseJSON(getFile("/car.json")), allFiles());
   * ---
   */
  public this(JSONValue manifest, string[] files, Database db, ref LogFunctions loggers) {
    this.loggers = loggers;

    // Required fields
    try {
      this.packageName = manifest["package"].get!string;
      this.packageVersionString = manifest["version"].get!string;
      this.packageVersion = SemVer(this.packageVersionString);

      if (!packageVersion.isValid) {
        loggers.warn("Trying to fix invalid version");

        auto v = packageVersionString.matchFirst(
          regex(`^(?:\d+:)?(\d+)(?:\.(\d+))?(?:\.(\d+))?`));

        packageVersionString = v.empty ? "0.0.0+invalid" :
          to!string(to!ulong(v[1])) ~ "." ~
          to!string(to!ulong(v[2].length ? v[2] : "0")) ~ "." ~
          to!string(to!ulong(v[3].length ? v[3] : "0"));

        packageVersion = SemVer(packageVersionString);
      }
    } catch (JSONException e) {
      loggers.error("Incomplete or incorrect Car manifest in " ~ packageFileName ~ ".");
      loggers.verbose("Found while parsing required fields; " ~ e.msg);
      isValid = false;
    }

    // Optional fields
    try {
      this.packageLicense = manifest["license"].get!string;
    } catch (Exception) { /* no need to show error */ }

    try {
      this.packageDescription = manifest["description"].get!string;
    } catch (Exception) { /* no need to show error */ }

    try {
      this.packageNotes = manifest["notes"].array.map!(v => v.str).array;
    } catch (Exception) { /* no need to show error */ }

    try {
      this.commands = manifest["execute"].array.map!(v => v.str).array;
    } catch (Exception) { /* no need to show error */ }

    try {
      this.packageAuthors = manifest["authors"].array.map!(
        author => tuple(
          author["name"].str,
          author["email"].str
        )
      ).assocArray;
    } catch (Exception) { /* no need to show error */ }

    try {
      this.deps = [];
      foreach (entry; manifest["dependencies"].object.byKeyValue) {
        this.deps ~= Dependency(entry.key, entry.value.str, db);
      }
    } catch (Exception) { /* no need to show error */ }

    // Generated fields
    this.installedFiles = files;

    this.db = db;
  }


  /** 
   * Constructor for AppImage installations
   */
  public this(string[] files, Database db, string basename) {
    this.installedFiles = files;
    this.packageName = basename;
    this.packageVersionString = "1.0.0+unknown.appimage.installation";
    this.packageVersion = SemVer(this.packageVersionString);
  }

  /**
   * Using functions in rac.database, write all the package
   * fields to the Car database.
   */
  public bool writeRecords() {
    return db.addPackageRecord(this, loggers);
  }
}

/// Status of package resolution.
enum DependencyResolution {
  /// Package is installed and its version range is satisfied
  InstalledOk,

  /// Package is installed but its version range is not satisfied
  InstalledWrongVersion,

  /// Package is not installed
  NotInstalled
}

/**
 * A dependency of another package.
 *
 * See_Also:
 *   DependencyResolution
 */
struct Dependency {
  /// Remote package name of the dependency
  public string packageName;

  /// Version range for the dependency
  public SemVerRange versionRange;

  /// Original version range text, retained for diagnostics.
  public string versionRangeString;

  /**
   * Check if the package satisfies the version range.
   *
   * Notes:
   *   - To check the result, see `Dependency.resolutionStatus`.
   *
   * Params:
   *   packageName = package to check
   *   versionRange = version range to be satisfied
   *   db = car installs database to check for package
   */
  public this(string packageName, string versionRange, Database db) {
    this.packageName = packageName;
    this.versionRangeString = versionRange;
    this.versionRange = SemVerRange(versionRange);

    string ver = db.getPackageVersion(packageName);
    if (ver == "") {
      resolutionStatus = DependencyResolution.NotInstalled;
    } else {
      if (SemVer(ver).satisfies(this.versionRange)) {
        resolutionStatus = DependencyResolution.InstalledOk;
      } else {
        resolutionStatus = DependencyResolution.InstalledWrongVersion;
      }
    }
  }

  /// Status of the dependency resolution
  public DependencyResolution resolutionStatus;
}
