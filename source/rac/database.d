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
    foreach (file; from.installedFiles) {
      db.execute(
        "INSERT INTO installed_files (path, package) VALUES (?, ?)",
        file, from.packageName
      );
    }
  } catch (SqliteException) {
    return false;
  }

  return true;
}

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
