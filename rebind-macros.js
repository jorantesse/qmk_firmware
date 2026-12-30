// Rebinds the macro keys of the `bit` keymap. Usage: node rebind-macros.js
//
//   p   types line 1 of macro-emails.txt
//   \   types line 2 of macro-emails.txt
//   ;   increments pwd_counter
//   '   types the password if pwd_counter is 2; always resets the counter
//
// The resulting keymap.c contains secrets, so it must stay out of git.
const fs = require("node:fs");
const path = require("node:path");
const readline = require("node:readline");
const { Writable } = require("node:stream");
const { spawnSync } = require("node:child_process");
const { makeMacro } = require("./make-macro.js");

const KEYMAP = path.join(__dirname, "keyboards/zsa/moonlander/keymaps/bit/keymap.c");
const BACKUP = `${KEYMAP}.bak`;
const EMAILS = path.join(__dirname, "macro-emails.txt");
const COUNTER = "pwd_counter";
const DELAY_MS = 100;

/** Splits on commas that aren't inside parentheses. */
function splitArgs(text) {
    const args = [""];
    let depth = 0;
    for (const c of text) {
        if (c === "," && depth === 0) {
            args.push("");
            continue;
        }
        if (c === "(") depth++;
        if (c === ")") depth--;
        args[args.length - 1] += c;
    }
    return args.map((arg) => arg.trim());
}

/** Returns one array of keycodes per layer; the same index is the same physical key. */
function parseLayers(source) {
    const layers = [];
    for (const match of source.matchAll(/\[(\d+)\]\s*=\s*LAYOUT\w*\(/g)) {
        const start = match.index + match[0].length;
        let end = start;
        for (let depth = 1; depth > 0; end++) {
            if (end >= source.length) throw new Error(`layer ${match[1]} has unbalanced parentheses`);
            if (source[end] === "(") depth++;
            if (source[end] === ")") depth--;
        }
        layers[Number(match[1])] = splitArgs(source.slice(start, end - 1));
    }
    if (!layers[0]) throw new Error("no base layer found in keymap");
    return layers;
}

/** Lists which macro is triggered by which key, named after its base layer keycode. */
function findMacros(layers) {
    return layers.flatMap((layer, number) =>
        layer.flatMap((code, i) => (/^ST_MACRO_\d+$/.test(code) ? [{ macro: code, layer: number, key: layers[0][i] }] : [])),
    );
}

function macroForKey(macros, ...keycodes) {
    const found = macros.filter(({ key }) => keycodes.includes(key));
    if (found.length !== 1) throw new Error(`expected exactly one macro on ${keycodes[0]}, found ${found.length}`);
    const { macro } = found[0];
    if (macros.filter((m) => m.macro === macro).length !== 1) throw new Error(`${macro} is bound to several keys`);
    return macro;
}

function replaceMacro(source, macro, statements) {
    const pattern = new RegExp(`case ${macro}:[\\s\\S]*?\\bbreak;`);
    if (!pattern.test(source)) throw new Error(`no case for ${macro} in keymap`);
    const body = statements.map((line) => `      ${line}\n`).join("");
    return source.replace(pattern, () => `case ${macro}:\n    if (record->event.pressed) {\n${body}    }\n    break;`);
}

function prompt(question, { hidden = false } = {}) {
    return new Promise((resolve, reject) => {
        const silent = new Writable({ write: (_chunk, _encoding, done) => done() });
        if (hidden) process.stdout.write(question);
        const rl = readline.createInterface({
            input: process.stdin,
            output: hidden ? silent : process.stdout,
            terminal: true,
            historySize: 0,
            prompt: hidden ? "" : question,
        });
        let answer = null;
        rl.on("line", (line) => {
            answer = line;
            rl.close();
        });
        rl.on("close", () => {
            if (hidden || answer === null) process.stdout.write("\n");
            answer === null ? reject(new Error("cancelled")) : resolve(answer);
        });
        rl.prompt();
    });
}

/** Reads the email addresses, asking for them first if the file is missing or empty. */
async function readEmails() {
    const content = fs.existsSync(EMAILS) ? fs.readFileSync(EMAILS, "utf8") : "";
    const emails = content.split("\n").map((line) => line.trim()).filter(Boolean);
    if (emails.length === 0) {
        if (!process.stdin.isTTY) throw new Error(`${EMAILS} is empty; it needs two lines, one email address each`);
        for (const key of ["p", "\\"]) {
            const email = (await prompt(`Email address for ${key}: `)).trim();
            if (!email) throw new Error("email address is empty");
            makeMacro(email); // throws if it contains characters we can't type
            emails.push(email);
        }
        fs.writeFileSync(EMAILS, `${emails.join("\n")}\n`, { mode: 0o600 });
        console.log("saved macro-emails.txt");
    }
    if (emails.length !== 2) throw new Error(`expected 2 email addresses in ${EMAILS}, found ${emails.length}`);
    return emails;
}

/** Prompts without echo, or reads stdin if piped. Not an argument: those end up in shell history. */
async function readPassword() {
    let password;
    if (process.stdin.isTTY) {
        password = await prompt("Password: ", { hidden: true });
        if ((await prompt("Repeat password: ", { hidden: true })) !== password) throw new Error("passwords don't match");
    } else {
        password = fs.readFileSync(0, "utf8").replace(/\r?\n$/, "");
    }
    if (!password) throw new Error("password is empty");
    return password;
}

/** Refuses to continue if git could pick up the files containing secrets. */
function assertIgnored(file) {
    // check-ignore also fails for tracked files, even if a pattern matches
    const { status } = spawnSync("git", ["check-ignore", "-q", file], { cwd: __dirname });
    if (status !== 0) throw new Error(`${file} is tracked or not ignored by git (try: git rm --cached <file>)`);
}

async function main() {
    assertIgnored(KEYMAP);
    assertIgnored(EMAILS);

    const fromBackup = !fs.existsSync(KEYMAP);
    if (fromBackup) console.log("keymap.c is missing, starting from keymap.c.bak");
    const original = fs.readFileSync(fromBackup ? BACKUP : KEYMAP, "utf8");

    const macros = findMacros(parseLayers(original));
    for (const { macro, layer, key } of macros) console.log(`${macro}: layer ${layer} + ${key}`);
    const email1Macro = macroForKey(macros, "KC_P");
    const email2Macro = macroForKey(macros, "KC_BSLS", "KC_BACKSLASH");
    const countMacro = macroForKey(macros, "KC_SCLN", "KC_SEMICOLON");
    const passwordMacro = macroForKey(macros, "KC_QUOT", "KC_QUOTE");

    const [email1, email2] = await readEmails();
    const password = await readPassword();

    let source = original;
    source = replaceMacro(source, email1Macro, [makeMacro(email1, DELAY_MS)]);
    source = replaceMacro(source, email2Macro, [makeMacro(email2, DELAY_MS)]);
    source = replaceMacro(source, countMacro, [`${COUNTER}++;`]);
    source = replaceMacro(source, passwordMacro, [
        `if (${COUNTER} == 2) {`,
        `  ${makeMacro(password, DELAY_MS)}`,
        "}",
        `${COUNTER} = 0;`,
    ]);

    if (!original.includes(COUNTER)) {
        const handler = "bool process_record_user(";
        if (!source.includes(handler)) throw new Error("process_record_user not found in keymap");
        source = source.replace(handler, () => `static uint8_t ${COUNTER} = 0;\n\n${handler}`);
        if (!fromBackup) {
            fs.copyFileSync(KEYMAP, BACKUP);
            console.log("saved the previous keymap as keymap.c.bak");
        }
    }
    fs.writeFileSync(KEYMAP, source, { mode: 0o600 });
    console.log("updated keymap.c");
}

main().catch((error) => {
    console.error(`error: ${error.message}`);
    process.exitCode = 1;
});
