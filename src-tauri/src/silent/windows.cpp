#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <uiautomation.h>
#include <shellapi.h>
#include <shlobj.h>
#include <wrl/client.h>
#include <cwchar>
using Microsoft::WRL::ComPtr;

struct FocusProbe {
    HRESULT init = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    ComPtr<IUIAutomation> automation;
    FocusProbe() {
        if (SUCCEEDED(init) || init == RPC_E_CHANGED_MODE)
            CoCreateInstance(CLSID_CUIAutomation, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&automation));
    }
    ~FocusProbe() { automation.Reset(); if (SUCCEEDED(init)) CoUninitialize(); }
};

extern "C" bool tock_context(char *app, size_t capacity) {
    if (GetSystemMetrics(SM_REMOTECONTROL) || GetSystemMetrics(SM_REMOTESESSION)) return true;
    DWORD pid = 0;
    GetWindowThreadProcessId(GetForegroundWindow(), &pid);
    HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
    if (!process) return true;
    wchar_t path[1024];
    DWORD length = ARRAYSIZE(path);
    BOOL found = QueryFullProcessImageNameW(process, 0, path, &length);
    CloseHandle(process);
    if (!found) return true;
    const wchar_t *slash = wcsrchr(path, L'\\');
    WideCharToMultiByte(CP_UTF8, 0, slash ? slash + 1 : path, -1, app, static_cast<int>(capacity), nullptr, nullptr);
    QUERY_USER_NOTIFICATION_STATE state;
    if (SUCCEEDED(SHQueryUserNotificationState(&state)) && state == QUNS_PRESENTATION_MODE) return true;
    thread_local FocusProbe probe;
    ComPtr<IUIAutomationElement> focus;
    BOOL password = FALSE;
    if (!probe.automation || FAILED(probe.automation->GetFocusedElement(&focus)) || !focus) return true;
    return FAILED(focus->get_CurrentIsPassword(&password)) || password;
}
