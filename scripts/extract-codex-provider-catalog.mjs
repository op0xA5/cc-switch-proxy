#!/usr/bin/env node

import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";

const [inputPath, outputPath] = process.argv.slice(2);

if (!inputPath || !outputPath) {
  console.error(
    "usage: extract-codex-provider-catalog.mjs <codexProviderPresets.ts> <output.json>",
  );
  process.exit(2);
}

const source = readFileSync(inputPath, "utf8");
const arrayBody = extractPresetArray(source);
const providerObjects = splitTopLevel(arrayBody)
  .map((entry) => entry.trim())
  .filter((entry) => entry.startsWith("{"));

if (providerObjects.length === 0) {
  fail("no Codex provider presets found");
}

const seenIds = new Map();
const providers = providerObjects.map((objectText, index) => {
  const name = readStringProperty(objectText, "name");
  if (!name) fail(`provider at index ${index} has no name`);

  const config = readConfig(objectText);
  const catalogModels = readModelCatalog(objectText);
  const defaultModel = config.model ?? catalogModels[0]?.id ?? null;
  const models = catalogModels.length
    ? catalogModels
    : defaultModel
      ? [{ id: defaultModel, displayName: defaultModel }]
      : [];
  const reasoningConfig = readReasoningConfig(objectText);
  const apiFormat =
    readStringProperty(objectText, "apiFormat") ?? "openai_responses";
  const idBase = config.providerName ?? name;

  return {
    id: uniqueId(slugify(idBase) || `codex-${index}`, seenIds),
    name,
    category: readStringProperty(objectText, "category"),
    apiFormat,
    baseUrl: config.baseUrl,
    defaultModel,
    models: models.map((model) => ({
      ...model,
      reasoning: reasoningForModel(model.id, apiFormat, reasoningConfig),
    })),
    ccSwitchReasoning: reasoningConfig,
  };
});

const nonOfficialWithModels = providers.filter(
  (provider) => provider.category !== "official" && provider.models.length > 0,
);
if (nonOfficialWithModels.length === 0) {
  fail("extracted provider catalog has no usable non-official providers");
}

const catalog = {
  generatedAt: new Date().toISOString(),
  source: "src/config/codexProviderPresets.ts",
  sourceBytes: Buffer.byteLength(source),
  providerCount: providers.length,
  providers,
};

mkdirSync(dirname(outputPath), { recursive: true });
writeFileSync(outputPath, `${JSON.stringify(catalog, null, 2)}\n`);
console.error(
  `wrote ${providers.length} Codex providers (${nonOfficialWithModels.length} with models) to ${outputPath}`,
);

function fail(message) {
  console.error(`provider catalog extraction failed: ${message}`);
  process.exit(1);
}

function extractPresetArray(text) {
  const marker = "export const codexProviderPresets";
  const markerIndex = text.indexOf(marker);
  if (markerIndex === -1) fail("missing codexProviderPresets export");
  const equalsIndex = text.indexOf("=", markerIndex);
  if (equalsIndex === -1) fail("missing codexProviderPresets assignment");
  const start = text.indexOf("[", equalsIndex);
  if (start === -1) fail("missing codexProviderPresets array");
  return readBalanced(text, start, "[", "]").body;
}

function readConfig(objectText) {
  const generated = objectText.match(
    /config\s*:\s*generateThirdPartyConfig\s*\(\s*"((?:\\.|[^"])*)"\s*,\s*"((?:\\.|[^"])*)"(?:\s*,\s*"((?:\\.|[^"])*)")?/s,
  );
  if (generated) {
    return {
      providerName: unescapeJsString(generated[1]),
      baseUrl: unescapeJsString(generated[2]),
      model: generated[3] ? unescapeJsString(generated[3]) : "gpt-5.5",
    };
  }

  const template = objectText.match(/config\s*:\s*`([\s\S]*?)`/);
  if (!template) return {};

  const configText = template[1];
  return {
    providerName: readTomlString(configText, "name"),
    baseUrl: readTomlString(configText, "base_url"),
    model: readTomlString(configText, "model"),
  };
}

function readModelCatalog(objectText) {
  const keyIndex = objectText.indexOf("modelCatalog");
  if (keyIndex === -1) return [];
  const callIndex = objectText.indexOf(
    "modelCatalog",
    keyIndex + "modelCatalog".length,
  );
  if (callIndex === -1) return [];
  const parenIndex = objectText.indexOf("(", callIndex);
  if (parenIndex === -1) return [];
  const callBody = readBalanced(objectText, parenIndex, "(", ")").body.trim();
  if (!callBody.startsWith("[")) return [];

  const arrayBody = readBalanced(callBody, 0, "[", "]").body;
  return splitTopLevel(arrayBody)
    .map((entry) => entry.trim())
    .filter(Boolean)
    .map((entry) => {
      const stringEntry = entry.match(/^"((?:\\.|[^"])*)"$/);
      if (stringEntry) {
        const id = unescapeJsString(stringEntry[1]);
        return { id, displayName: id };
      }
      const id = readStringProperty(entry, "model");
      if (!id) fail(`modelCatalog entry missing model: ${entry.slice(0, 80)}`);
      return {
        id,
        displayName: readStringProperty(entry, "displayName") ?? id,
        contextWindow: readNumberProperty(entry, "contextWindow"),
      };
    });
}

function readReasoningConfig(objectText) {
  const keyIndex = objectText.indexOf("codexChatReasoning");
  if (keyIndex === -1) return null;
  const braceIndex = objectText.indexOf("{", keyIndex);
  if (braceIndex === -1) return null;
  const body = readBalanced(objectText, braceIndex, "{", "}").body;
  return {
    supportsThinking: readBoolProperty(body, "supportsThinking"),
    supportsEffort: readBoolProperty(body, "supportsEffort"),
    thinkingParam: readStringProperty(body, "thinkingParam"),
    effortParam: readStringProperty(body, "effortParam"),
    effortValueMode: readStringProperty(body, "effortValueMode"),
    outputFormat: readStringProperty(body, "outputFormat"),
  };
}

function reasoningForModel(modelId, apiFormat, config) {
  if (config?.supportsEffort) {
    return {
      kind: "effort",
      default: "high",
      options: effortOptions(config.effortValueMode),
      effectiveLevel: true,
    };
  }
  if (config?.supportsThinking) {
    return {
      kind: "toggle",
      default: "high",
      options: ["off", "high"],
      effectiveLevel: false,
    };
  }
  if (apiFormat === "openai_responses" && supportsOpenAiReasoning(modelId)) {
    return {
      kind: "effort",
      default: "high",
      options: ["minimal", "low", "medium", "high", "xhigh"],
      effectiveLevel: true,
    };
  }
  return {
    kind: "none",
    default: null,
    options: [],
    effectiveLevel: false,
  };
}

function effortOptions(mode) {
  if (mode === "low_high") return ["low", "high"];
  if (mode === "openrouter") {
    return ["minimal", "low", "medium", "high", "xhigh"];
  }
  return ["low", "medium", "high", "xhigh"];
}

function supportsOpenAiReasoning(modelId) {
  const model = String(modelId ?? "")
    .toLowerCase()
    .split("/")
    .pop();
  return /^o\d/.test(model) || /^gpt-[5-9]/.test(model);
}

function readStringProperty(text, property) {
  const pattern = new RegExp(`${property}\\s*:\\s*"((?:\\\\.|[^"])*)"`);
  const match = text.match(pattern);
  return match ? unescapeJsString(match[1]) : null;
}

function readNumberProperty(text, property) {
  const pattern = new RegExp(`${property}\\s*:\\s*(\\d+)`);
  const match = text.match(pattern);
  return match ? Number(match[1]) : undefined;
}

function readBoolProperty(text, property) {
  const pattern = new RegExp(`${property}\\s*:\\s*(true|false)`);
  const match = text.match(pattern);
  return match ? match[1] === "true" : null;
}

function readTomlString(text, key) {
  const pattern = new RegExp(`^\\s*${key}\\s*=\\s*"([^"]*)"`, "m");
  const match = text.match(pattern);
  return match ? unescapeJsString(match[1]) : null;
}

function readBalanced(text, start, open, close) {
  let depth = 0;
  let quote = null;
  let escaped = false;
  let lineComment = false;
  let blockComment = false;

  for (let index = start; index < text.length; index += 1) {
    const char = text[index];
    const next = text[index + 1];

    if (lineComment) {
      if (char === "\n") lineComment = false;
      continue;
    }
    if (blockComment) {
      if (char === "*" && next === "/") {
        blockComment = false;
        index += 1;
      }
      continue;
    }
    if (quote) {
      if (escaped) {
        escaped = false;
      } else if (char === "\\") {
        escaped = true;
      } else if (char === quote) {
        quote = null;
      }
      continue;
    }
    if (char === "/" && next === "/") {
      lineComment = true;
      index += 1;
      continue;
    }
    if (char === "/" && next === "*") {
      blockComment = true;
      index += 1;
      continue;
    }
    if (char === '"' || char === "'" || char === "`") {
      quote = char;
      continue;
    }
    if (char === open) {
      depth += 1;
      continue;
    }
    if (char === close) {
      depth -= 1;
      if (depth === 0) {
        return {
          body: text.slice(start + 1, index),
          end: index,
        };
      }
    }
  }

  fail(`unclosed balanced block ${open}${close}`);
}

function splitTopLevel(text) {
  const parts = [];
  let start = 0;
  let braces = 0;
  let brackets = 0;
  let parens = 0;
  let quote = null;
  let escaped = false;
  let lineComment = false;
  let blockComment = false;

  for (let index = 0; index < text.length; index += 1) {
    const char = text[index];
    const next = text[index + 1];

    if (lineComment) {
      if (char === "\n") lineComment = false;
      continue;
    }
    if (blockComment) {
      if (char === "*" && next === "/") {
        blockComment = false;
        index += 1;
      }
      continue;
    }
    if (quote) {
      if (escaped) {
        escaped = false;
      } else if (char === "\\") {
        escaped = true;
      } else if (char === quote) {
        quote = null;
      }
      continue;
    }
    if (char === "/" && next === "/") {
      lineComment = true;
      index += 1;
      continue;
    }
    if (char === "/" && next === "*") {
      blockComment = true;
      index += 1;
      continue;
    }
    if (char === '"' || char === "'" || char === "`") {
      quote = char;
      continue;
    }
    if (char === "{") braces += 1;
    else if (char === "}") braces -= 1;
    else if (char === "[") brackets += 1;
    else if (char === "]") brackets -= 1;
    else if (char === "(") parens += 1;
    else if (char === ")") parens -= 1;
    else if (char === "," && braces === 0 && brackets === 0 && parens === 0) {
      parts.push(text.slice(start, index));
      start = index + 1;
    }
  }

  parts.push(text.slice(start));
  return parts;
}

function slugify(value) {
  return String(value)
    .normalize("NFKD")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "");
}

function uniqueId(base, seen) {
  const count = seen.get(base) ?? 0;
  seen.set(base, count + 1);
  return count === 0 ? base : `${base}-${count + 1}`;
}

function unescapeJsString(value) {
  return value.replace(/\\(["\\/bfnrt])/g, (_, char) => {
    switch (char) {
      case "b":
        return "\b";
      case "f":
        return "\f";
      case "n":
        return "\n";
      case "r":
        return "\r";
      case "t":
        return "\t";
      default:
        return char;
    }
  });
}
