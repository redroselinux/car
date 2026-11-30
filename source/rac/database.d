module rac.database;
import rac.formats;
import d2sqlite3;

/// Functions to use with a database from a Rac class.

/**
 * Add a database record for a newly installed package.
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
  } return true;
}

/**
 * Check wheter a package is already installed.
 */
bool packageAlreadyInstalled(Database db, string name) {
  auto stmt = db.prepare("SELECT 1 FROM installed_packages WHERE name = ?");
  stmt.bind(1, name);
  return !stmt.execute().empty;
}
