import { execFile } from "node:child_process";
import { copyFile, mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { promisify } from "node:util";
import { expect, it } from "vitest";

const runFile = promisify(execFile);
const scriptDirectory = resolve(__dirname, "../../../scripts");

it.each([
    { scheme: "REFLEX", upload: undefined, shouldUpload: false, archiveExit: 0 },
    { scheme: "REFLEXAdmin", upload: undefined, shouldUpload: false, archiveExit: 0 },
    { scheme: "REFLEX", upload: "0", shouldUpload: false, archiveExit: 0 },
    { scheme: "REFLEX", upload: "true", shouldUpload: false, archiveExit: 0 },
    { scheme: "REFLEX", upload: "1", shouldUpload: true, archiveExit: 0 },
    { scheme: "REFLEXAdmin", upload: "1", shouldUpload: true, archiveExit: 0 },
    { scheme: "REFLEX", upload: "1", shouldUpload: false, archiveExit: 73 },
])("archives $scheme with symbol upload=$upload and archive exit=$archiveExit", async ({ scheme, upload, shouldUpload, archiveExit }) => {
    const directory = await mkdtemp(join(tmpdir(), "reflex-ios-release-script-"));
    try {
        const archive = join(directory, "archive.xcarchive");
        const derivedData = join(directory, "derived-data");
        const firebaseSDK = join(derivedData, "SourcePackages/checkouts/firebase-ios-sdk/Crashlytics");
        const uploadLog = join(directory, "upload-request.txt");
        await mkdir(join(directory, "scripts"));
        await mkdir(join(directory, "bin"));
        await mkdir(join(directory, "clients/ios/REFLEX.xcodeproj"), { recursive: true });
        await mkdir(join(directory, `clients/ios/${scheme}`));
        await mkdir(join(archive, `Products/Applications/${scheme}.app`), { recursive: true });
        await mkdir(firebaseSDK, { recursive: true });
        for (const name of ["build-ios-release.sh", "generate-archive-framework-dsyms.sh"]) {
            await copyFile(join(scriptDirectory, name), join(directory, "scripts", name));
        }
        const googlePlist = join(directory, `clients/ios/${scheme}/GoogleService-Info.plist`);
        await writeFile(googlePlist, "synthetic configuration, not a Firebase credential");
        await writeFile(join(directory, "bin/xcodebuild"),
            '#!/bin/sh\nprintf "%s\\n" "$@" > "$REFLEX_TEST_BUILD_LOG"\nexit "$REFLEX_TEST_ARCHIVE_EXIT"\n', { mode: 0o700 });
        await writeFile(join(firebaseSDK, "upload-symbols"),
            '#!/bin/sh\nprintf "%s\\n" "$@" >> "$REFLEX_TEST_UPLOAD_LOG"\n', { mode: 0o700 });
        const result = await runFile("/bin/sh", [join(directory, "scripts/build-ios-release.sh")], {
            env: {
                PATH: `${join(directory, "bin")}:/usr/bin:/bin`,
                HOME: directory,
                TMPDIR: directory,
                REFLEX_IOS_SCHEME: scheme,
                REFLEX_IOS_RELEASE_BUILD_NUMBER: "18",
                REFLEX_IOS_RELEASE_MARKETING_VERSION: "2.0",
                REFLEX_ADMIN_IOS_RELEASE_BUILD_NUMBER: "12",
                REFLEX_ADMIN_IOS_RELEASE_MARKETING_VERSION: "1.1",
                REFLEX_IOS_ARCHIVE_PATH: archive,
                REFLEX_IOS_DERIVED_DATA_PATH: derivedData,
                REFLEX_TEST_BUILD_LOG: join(directory, "build-request.txt"),
                REFLEX_TEST_UPLOAD_LOG: uploadLog,
                REFLEX_TEST_ARCHIVE_EXIT: String(archiveExit),
                ...(upload === undefined ? {} : { REFLEX_IOS_UPLOAD_CRASHLYTICS_SYMBOLS: upload }),
            },
            timeout: 5000,
        }).then(
            ({ stdout }) => ({ code: 0, stdout }),
            (error: unknown) => {
                if (!(error instanceof Error) || !("code" in error) || !("stdout" in error)) throw error;
                return { code: error.code, stdout: String(error.stdout) };
            },
        );
        expect(result.code).toBe(archiveExit);
        const buildArguments = (await readFile(join(directory, "build-request.txt"), "utf8")).trim().split("\n");
        expect(buildArguments).toEqual([
            "-project", join(directory, "clients/ios/REFLEX.xcodeproj"),
            "-scheme", scheme,
            "-configuration", "Release",
            "-destination", "generic/platform=iOS",
            "-derivedDataPath", derivedData,
            "-archivePath", archive,
            `CURRENT_PROJECT_VERSION=${scheme === "REFLEX" ? "18" : "12"}`,
            `MARKETING_VERSION=${scheme === "REFLEX" ? "2.0" : "1.1"}`,
            "clean", "archive",
        ]);
        if (archiveExit === 0) expect(result.stdout).toContain(`Archive:\n  ${archive}`);
        else expect(result.stdout).not.toContain("Archive:");
        if (shouldUpload) {
            expect((await readFile(uploadLog, "utf8")).trim().split("\n"))
                .toEqual(["-gsp", googlePlist, "-p", "ios", join(archive, "dSYMs")]);
        } else {
            await expect(readFile(uploadLog, "utf8")).rejects.toMatchObject({ code: "ENOENT" });
            if (archiveExit === 0) expect(result.stdout).toContain("Skipping Crashlytics dSYM upload");
        }
    } finally {
        await rm(directory, { recursive: true, force: true });
    }
}, 10000);
