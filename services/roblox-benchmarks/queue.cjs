"use strict";
const {DatabaseSync} = require("node:sqlite");

function openQueue(file) {
    const db = new DatabaseSync(file);
    db.exec(`
        PRAGMA journal_mode=WAL;
        PRAGMA synchronous=FULL;
        CREATE TABLE IF NOT EXISTS inbox (
            key TEXT PRIMARY KEY, request TEXT NOT NULL, arrived INTEGER NOT NULL,
            state TEXT NOT NULL DEFAULT 'pending', attempt INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE IF NOT EXISTS pairs (
            key TEXT PRIMARY KEY, day TEXT NOT NULL, units INTEGER NOT NULL,
            state TEXT NOT NULL DEFAULT 'reserved', check_id INTEGER
        );
        CREATE TABLE IF NOT EXISTS notices (key TEXT PRIMARY KEY, text TEXT NOT NULL);
        CREATE INDEX IF NOT EXISTS inbox_pending ON inbox(state, arrived);
        CREATE INDEX IF NOT EXISTS pairs_day ON pairs(day);
    `);
    return {
        enqueue(delivery, requests, now = Date.now()) {
            const add = db.prepare("INSERT OR IGNORE INTO inbox(key, request, arrived) VALUES (?, ?, ?)");
            db.exec("BEGIN IMMEDIATE");
            try {
                requests.forEach((request, i) => add.run(delivery + ":" + i, JSON.stringify(request), now));
                db.exec("COMMIT");
            } catch (error) { db.exec("ROLLBACK"); throw error; }
        },
        next(now = Date.now()) {
            const row = db.prepare(`SELECT * FROM inbox WHERE state='pending' AND arrived<=?
                ORDER BY arrived LIMIT 1`).get(now);
            return row && {...row, request: JSON.parse(row.request)};
        },
        done(key) { db.prepare("UPDATE inbox SET state='done' WHERE key=?").run(key); },
        retry(row, now = Date.now()) {
            if (row.attempt >= 3) this.done(row.key);
            else db.prepare("UPDATE inbox SET attempt=attempt+1, arrived=? WHERE key=?")
                .run(now + (row.attempt + 1) * 30000, row.key);
        },
        reserve(key, day, units, limit) {
            db.exec("BEGIN IMMEDIATE");
            try {
                const existing = db.prepare("SELECT * FROM pairs WHERE key=?").get(key);
                const used = db.prepare("SELECT COALESCE(SUM(units),0) AS n FROM pairs WHERE day=?").get(day).n;
                const result = existing ? "duplicate" : used + units > limit ? "budget" : "ok";
                if (result === "ok") db.prepare("INSERT INTO pairs(key, day, units) VALUES (?, ?, ?)").run(key, day, units);
                db.exec("COMMIT");
                return result;
            } catch (error) { db.exec("ROLLBACK"); throw error; }
        },
        setCheck(key, id) { db.prepare("UPDATE pairs SET check_id=? WHERE key=?").run(id, key); },
        reserved(key) { return db.prepare("SELECT * FROM pairs WHERE key=? AND state='reserved'").get(key); },
        notice(key) { return db.prepare("SELECT text FROM notices WHERE key=?").get(key)?.text; },
        note(key, text) { db.prepare("REPLACE INTO notices(key,text) VALUES (?,?)").run(key,text); },
        finish(key) { db.prepare("UPDATE pairs SET state='done' WHERE key=?").run(key); },
        prune(now) { db.prepare("DELETE FROM inbox WHERE state='done' AND arrived<?").run(now-7*86400000); },
        close() { db.close(); },
    };
}
module.exports = {openQueue};
