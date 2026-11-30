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
  public this(JSONValue manifest, string[] files, Database db) {
    // Required fields
    try {
      this.packageName = manifest["package"].get!string;
      this.packageVersion = SemVer(manifest["version"].get!string);
      this.packageLicense = manifest["license"].get!string;

      assert(packageVersion.isValid, "Package version is not valid");
    } catch (JSONException e) {
      loggers.error("Incomplete or incorrect Car manifest in " ~ packageFileName ~ ".");
      loggers.verbose("Found while parsing required fields; " ~ e.msg);
    }

    // Optional fields
    try {
      this.packageDescription = manifest["description"].get!string;
      this.packageNotes = manifest["notes"].array.map!(v => v.str).array;
      this.packageAuthors = manifest["authors"].array.map!(
        author => tuple(
          author["name"].str,
          author["email"].str
        )
      ).assocArray;
    } catch (JSONException) { /* no need to show error */ }

    // Generated fields
    this.installedFiles = files;

    this.db = db;
  }

  /**
   * Using functions in rac.database, write all the package
   * fields to the Car database.
   */
  public void writeRecords() {
    db.addPackageRecord(this);
  }
}
