CREATE TABLE boards (id INTEGER PRIMARY KEY, "title" TEXT, "pos" REAL, "archived" INTEGER);
CREATE TABLE lists (id INTEGER PRIMARY KEY, "board" INTEGER, "title" TEXT, "pos" REAL, "archived" INTEGER);
CREATE TABLE cards (id INTEGER PRIMARY KEY, "list" INTEGER, "title" TEXT, "body" TEXT, "pos" REAL, "labels" INTEGER, "cover" INTEGER, "created" INTEGER, "opened" INTEGER, "archived" INTEGER);
CREATE TABLE labels (id INTEGER PRIMARY KEY, "board" INTEGER, "slot" INTEGER, "name" TEXT, "tint" INTEGER);
CREATE TABLE items (id INTEGER PRIMARY KEY, "card" INTEGER, "text" TEXT, "done" INTEGER, "pos" REAL);
CREATE TABLE events (id INTEGER PRIMARY KEY, "card" INTEGER, "kind" INTEGER, "text" TEXT, "at" INTEGER);
CREATE TABLE files (id INTEGER PRIMARY KEY, "card" INTEGER, "kind" INTEGER, "path" TEXT, "name" TEXT, "size" INTEGER, "w" INTEGER, "h" INTEGER, "count" INTEGER, "added" INTEGER);
