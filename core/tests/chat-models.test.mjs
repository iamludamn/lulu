import assert from "node:assert/strict";
import { test } from "node:test";
import { chatModelConfig, chatModelRef } from "../dist/agent/models.js";

const defaults = { provider: "deepseek", id: "deepseek-flash" };
const selected = { provider: "openai", id: "gpt-5.2" };
const available = [defaults, selected];
const models = { getAvailable: async () => available };

test("model config echoes the available effective default when no preference is set", async () => {
  const ref = chatModelRef({}, undefined);
  assert.deepEqual(await chatModelConfig(models, {}, undefined), {
    model: { provider: ref.provider, id: ref.modelId }, overridden: false, models: available,
  });
  assert.deepEqual((await chatModelConfig(models, {}, selected)).model, selected);
  assert.equal((await chatModelConfig({ getAvailable: async () => [selected] }, {}, undefined)).model, null);
});

test("an environment override echoes the active override model in model config", async () => {
  const env = { LULU_MODEL: "deepseek/deepseek-flash" };
  assert.deepEqual(await chatModelConfig(models, env, undefined), { model: defaults, overridden: true, models: available });
  assert.deepEqual(await chatModelConfig(models, env, selected), { model: defaults, overridden: true, models: available });
});
