module rac.database;
import rac.formats;
import d2sqlite3;

/// Functions to use with a database from a Rac class.

/**
 * Add database records for a newly installed package.
 *
 * Params:
 *   db = the database to insert records into
 *   from = PackageInfo to take info from to insert it
 *
 * Returns:
 *   true on success, false on failure (SqliteException is caught)
 */
bool addPackageRecord(Database db, PackageInfo from) {
  try {
    db.execute(
      "INSERT INTO installed_packages (name, hold, version) VALUES (?, ?, ?)",
      from.packageName, false, from.packageVersion.toString()
    );
  } catch (SqliteException) {
    return false;
  }

  try {
    db.run("BEGIN TRANSACTION;");
    foreach (file; from.installedFiles) {
      db.execute(
        "INSERT INTO installed_files (path, package) VALUES (?, ?)",
        file, from.packageName
      );
    }
    db.run("COMMIT;");
  } catch (SqliteException) {
    return false;
  }

  return true;
}

/** 
 * Delete the records of a package. This does NOT include deleting the
 * actual files of the package, which is done by getting the files of
 * the package using packageFilesList() and then deleting them.
 * 
 * Params:
 *   db = car installs db
 *   name = package to delete records of
 *
 * Returns: 
 *   success bool
 */
bool deletePackageRecord(Database db, string name) {
  try {
    db.execute("DELETE FROM installed_packages WHERE name = (?)", name);
    db.execute("DELETE FROM installed_files WHERE package = (?)", name);
  } catch (SqliteException) {
    return false;
  }

  return true;
}

/**
 * Check wheter a package is already installed.
 */
bool packageAlreadyInstalled(Database db, string name) {
  auto stmt = db.prepare("SELECT 1 FROM installed_packages WHERE name = (?)");
  stmt.bind(1, name);
  return !stmt.execute().empty;
}

/** 
 * Get the version of an installed package. 
 * 
 * Params:
 *   db = car installs db
 *   name = package to check
 *
 * Returns: 
 *   package version (string)
 */
string getPackageVersion(Database db, string name) {
  auto stmt = db.prepare("SELECT version FROM installed_packages WHERE name = (?)");
  stmt.bind(1, name);

  auto result = stmt.execute();
  if (result.empty) return "";
  return result.front().peek!string(0);
}

/**
 * List all files installed by a package
 */
string[] packageFilesList(Database db, string name) {
  auto stmt = db.prepare(
    "SELECT * FROM installed_files WHERE package = (?)"
  );
  stmt.bind(1, name);

  string[] files;

  foreach (row; stmt.execute()) {
    files ~= row.peek!string(0);
  }

  return files;
}

/** 
 * Write Car repository URLs.
 *
 * Params:
 *   db = car intalls database
 *   urls = repos to write
 *
 * Returns: 
 *   success bool
 */
bool writeRepos(Database db, string[] urls) {
  db.run("BEGIN TRANSACTION;");
  try {
    foreach (r; urls) db.execute("INSERT INTO repos (url) VALUES (?)", r);
  } catch (SqliteException) {
    return false;
  }
  db.run("COMMIT;");
  return true;
}
