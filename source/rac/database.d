module rac.database;
import rac.formats;
import d2sqlite3;
import rac.repo;
import rac;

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
bool addPackageRecord(Database db, PackageInfo from, ref LogFunctions loggers) {
  db.execute("BEGIN TRANSACTION;");

  try {
    db.execute(
      "INSERT INTO installed_packages (name, hold, version) VALUES (?, ?, ?)",
      from.packageName, false,
      from.packageVersionString.length ? from.packageVersionString : "invalid"
    );
  } catch (SqliteException e) {
    loggers.error(e.msg);

    db.run("ROLLBACK;");
    return false;
  }

  try {
    foreach (file; from.installedFiles) {
      db.execute(
        "INSERT INTO installed_files (path, package) VALUES (?, ?)",
        file, from.packageName
      );
    }
  } catch (SqliteException e) {
    loggers.error(e.msg);

    db.run("ROLLBACK;");
    return false;
  }

  db.run("COMMIT;");

  if (!from.isValid) {
    loggers.error("You have installed an invalid package. We failed to prevent installation.");
    loggers.error("To roll this back, you can run 'car delete' on the package.");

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
  db.execute("BEGIN TRANSACTION;");

  try {
    db.execute("DELETE FROM installed_packages WHERE name = (?)", name);
    db.execute("DELETE FROM installed_files WHERE package = (?)", name);
  } catch (SqliteException) {
    db.run("ROLLBACK;");
    return false;
  }

  db.execute("COMMIT;");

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
 *   loggers = car log funcs
 *   removeOld = remove all already written repos
 *
 * Returns: 
 *   success bool
 */
bool writeRepos(Database db, string[] urls, ref LogFunctions loggers, bool removeOld) {
  db.run("BEGIN TRANSACTION;");
  try {
    if (removeOld) db.execute("DELETE FROM repos;");
    foreach (r; urls) db.execute("INSERT INTO repos (url) VALUES (?)", r);
  } catch (SqliteException e) {
    loggers.error("Failed to write repos: " ~ e.msg);
    db.run("ROLLBACK;");
    return false;
  }
  db.run("COMMIT;");
  return true;
}

/** 
 * Remove Car repository.
 *
 * Params:
 *   db = car intalls database
 *   url = repo to remove
 */
bool removeRepo(Database db, string url) {
  db.run("BEGIN TRANSACTION;");

  try {
    db.execute("DELETE FROM repos WHERE url = (?)", url);
  } catch (SqliteException e) {
    db.run("ROLLBACK;");
    return false;
  }

  db.run("COMMIT;");
  return true;
}

/**
 * Get all installed repositories.
 * 
 * Params:
 *   db = car installs db
 */
string[] getRepos(Database db) {
  auto stmt = db.prepare("SELECT * FROM repos");

  string[] files;

  foreach (row; stmt.execute()) {
    files ~= row.peek!string(0);
  }

  return files;
}

/** 
 * Write a package to the packagelist.
 * 
 * Params:
 *   db = car installs db
 *   pkg = package to write
 */
bool writePackageToList(Database db, RepoNode pkg) {
  db.run("BEGIN TRANSACTION;");
  try {
    db.execute(`
      INSERT OR REPLACE INTO package_list (
        package, url, version, description, license, checksum
      ) VALUES (?, ?, ?, ?, ?, ?);
    `, pkg.pkg, pkg.url, pkg.ver, pkg.description, pkg.license, pkg.checksum);
  } catch (SqliteException) {
    db.run("ROLLBACK;");
    return false;
  }
  db.run("COMMIT;");
  return true;
}

/** 
 * Delete a table.
 * 
 * Params:
 *   db = car installs db
 *   table = table to delete
 */
bool deleteTable(Database db, string table) {
  db.run("BEGIN TRANSACTION;");
  try {
    db.execute("DELETE FROM " ~ table ~ ";");
  } catch (SqliteException) {
    db.run("ROLLBACK;");
    return false;
  }
  db.run("COMMIT;");
  return true;
}

/** 
 * Get a package.
 *
 * Params:
 *   db = car installs db
 *   pkg = package name
 *
 * Returns:
 *   RepoNode that equals RepoNode.init if the package isnt found
 */
RepoNode getPackage(Database db, string pkg) {
  auto stmt = db.prepare(
    "SELECT package, url, version, license, description, checksum " ~ 
    "FROM package_list WHERE package = ?"
  );

  stmt.bind(1, pkg);

  foreach (row; stmt.execute()) {
    return RepoNode(
      row.peek!string(0),
      row.peek!string(1),
      row.peek!string(2),
      row.peek!string(3),
      row.peek!string(4),
      row.peek!string(5)
    );
  }

  return RepoNode.init;
}

/**
 * Search repository packages by package name or description.
 */
string[] searchForPackages(Database db, string searchTerm) {
  auto stmt = db.prepare(
    "SELECT package FROM package_list " ~
    "WHERE package LIKE ? OR description LIKE ? ORDER BY package"
  );
  auto pattern = "%" ~ searchTerm ~ "%";
  stmt.bind(1, pattern);
  stmt.bind(2, pattern);

  string[] packages;
  foreach (row; stmt.execute()) {
    packages ~= row.peek!string(0);
  }

  return packages;
}

/**
 * Get all installed packages and their versions.
 */
string[string] getInstalledPackages(Database db) {
  auto stmt = db.prepare("SELECT name, version FROM installed_packages");

  string[string] packages;

  foreach (row; stmt.execute()) {
    packages[row.peek!string(0)] = row.peek!string(1);
  }

  return packages;
}

bool brakePackage(Database db, string pkg) {
  db.run("BEGIN TRANSACTION;");

  try {
    db.execute("INSERT OR REPLACE INTO brakes (name) VALUES (?)", pkg);
  } catch (SqliteException) {
    db.run("ROLLBACK;");
    return false;
  }

  db.run("COMMIT;");
  return true;
}

bool releasePackage(Database db, string pkg) {
  db.run("BEGIN TRANSACTION;");

  try {
    db.execute("DELETE FROM brakes WHERE name = (?)", pkg);
  } catch (SqliteException) {
    db.run("ROLLBACK;");
    return false;
  }

  db.run("COMMIT;");
  return true;
}

// absolutely not copy paste from other return array db func !!! /j
string[] getBraked(Database db) {
  auto stmt = db.prepare("SELECT * FROM brakes");

  string[] files;

  foreach (row; stmt.execute()) {
    files ~= row.peek!string(0);
  }

  return files;
}