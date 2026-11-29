import { readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";

export function d1Database(t, migration) {
  const sqlite = new DatabaseSync(":memory:");
  t.after(() => sqlite.close());
  sqlite.exec(readFileSync(new URL("../../../apps/cf/migrations/" + migration, import.meta.url), "utf8"));
  return {
    prepare(query) {
      const statement = sqlite.prepare(query);
      return {
        bind(...values) {
          const bindings = query.includes("?1")
            ? [Object.fromEntries(values.map((value, index) => [String(index + 1), value]))]
            : values;
          const read = () => ({ results: statement.all(...bindings).map((row) => ({ ...row })) });
          return {
            all: read, run: read,
            first(column) {
              const row = read().results[0];
              return (column === undefined ? row : row?.[column]) ?? null;
            },
          };
        },
      };
    },
    async batch(statements) {
      sqlite.exec("BEGIN");
      try {
        const result = statements.map((statement) => statement.all());
        sqlite.exec("COMMIT");
        return result;
      } catch (error) {
        sqlite.exec("ROLLBACK");
        throw error;
      }
    },
  };
}
