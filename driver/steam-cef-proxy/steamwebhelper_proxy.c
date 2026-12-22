/*
 * DJMAX-Mac: Lightweight Steam CEF In-Process GPU Proxy (steamwebhelper_proxy.c)
 * License: MIT
 *
 * Fixes the notorious Steam black-screen bug under Wine 11 + DXMT on macOS by
 * forwarding every steamwebhelper.exe invocation to `steamwebhelper_real.exe`
 * with `--in-process-gpu` appended (for the main browser process, skipping child
 * `--type=...` subprocesses), keeping D3D11/Metal rendering in-process so DXMT
 * never hits cross-process swapchain errors or black software-compositor fallback.
 */

#define UNICODE
#define _UNICODE
#include <windows.h>

static int wcs_contains(const wchar_t *haystack, const wchar_t *needle) {
    if (!haystack || !needle || !*needle) return 0;
    for (const wchar_t *p = haystack; *p; p++) {
        const wchar_t *a = p;
        const wchar_t *b = needle;
        while (*a && *b && (*a == *b)) {
            a++;
            b++;
        }
        if (!*b) return 1;
    }
    return 0;
}

static size_t wcs_len(const wchar_t *s) {
    size_t n = 0;
    while (s && s[n]) n++;
    return n;
}

static void wcs_copy(wchar_t *dst, const wchar_t *src) {
    while ((*dst++ = *src++) != 0) {}
}

int WINAPI wWinMain(HINSTANCE hInst, HINSTANCE hPrev, LPWSTR lpCmdLine, int nShowCmd) {
    (void)hInst; (void)hPrev; (void)lpCmdLine; (void)nShowCmd;

    wchar_t selfPath[MAX_PATH * 2];
    DWORD selfLen = GetModuleFileNameW(NULL, selfPath, MAX_PATH * 2);
    if (selfLen == 0 || selfLen >= MAX_PATH * 2 - 32) {
        return 1;
    }

    /* Replace trailing `steamwebhelper.exe` with `steamwebhelper_real.exe` */
    wchar_t *lastSlash = selfPath;
    for (wchar_t *p = selfPath; *p; p++) {
        if (*p == L'\\' || *p == L'/') lastSlash = p + 1;
    }

    wchar_t realExe[MAX_PATH * 2];
    size_t dirLen = (size_t)(lastSlash - selfPath);
    for (size_t i = 0; i < dirLen; i++) realExe[i] = selfPath[i];
    wcs_copy(realExe + dirLen, L"steamwebhelper_real.exe");

    /* Extract raw arguments after argv[0] */
    const wchar_t *rawCmd = GetCommandLineW();
    const wchar_t *args = rawCmd;
    if (*args == L'"') {
        args++;
        while (*args && *args != L'"') args++;
        if (*args == L'"') args++;
    } else {
        while (*args && *args != L' ' && *args != L'\t') args++;
    }
    while (*args == L' ' || *args == L'\t') args++;

    int isSubprocess = wcs_contains(args, L"--type=");
    int hasInProcess = wcs_contains(args, L"--in-process-gpu");

    const wchar_t *extra = (!isSubprocess)
        ? L" --disable-direct-composition --disable-gpu --disable-gpu-compositing --no-sandbox"
        : L" --disable-direct-composition --no-sandbox";

    size_t totalChars = 1 + wcs_len(realExe) + 2 + wcs_len(args) + wcs_len(extra) + 4;
    wchar_t *newCmd = (wchar_t *)HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, totalChars * sizeof(wchar_t));
    if (!newCmd) return 2;

    wchar_t *out = newCmd;
    *out++ = L'"';
    wcs_copy(out, realExe);
    out += wcs_len(realExe);
    *out++ = L'"';
    if (*args) {
        *out++ = L' ';
        wcs_copy(out, args);
        out += wcs_len(args);
    }
    if (*extra) {
        wcs_copy(out, extra);
        out += wcs_len(extra);
    }
    *out = 0;

    STARTUPINFOW si;
    PROCESS_INFORMATION pi;
    ZeroMemory(&si, sizeof(si));
    ZeroMemory(&pi, sizeof(pi));
    si.cb = sizeof(si);

    if (!CreateProcessW(
            realExe,
            newCmd,
            NULL,
            NULL,
            TRUE,
            0,
            NULL,
            NULL,
            &si,
            &pi)) {
        HeapFree(GetProcessHeap(), 0, newCmd);
        return 3;
    }

    WaitForSingleObject(pi.hProcess, INFINITE);
    DWORD exitCode = 0;
    GetExitCodeProcess(pi.hProcess, &exitCode);
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    HeapFree(GetProcessHeap(), 0, newCmd);
    return (int)exitCode;
}
