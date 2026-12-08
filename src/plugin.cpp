// EZGG Multi-Stream Chat: an OBS Studio plugin.
//
// It starts EZ Chat (data/ez-chat/ez-chat.exe, a small local web server that
// joins Twitch, Kick, YouTube, Rumble, Razo and TikTok chat) when OBS starts,
// stops it when OBS closes, and adds two docks that show its pages in OBS's
// built-in browser:
//   EZ Chat    http://127.0.0.1:17770/         chat, settings, events tab
//   EZ Events  http://127.0.0.1:17770/tracker  follows, subs, gifts, raids
// The Full and Lite installers ship the same plugin; only ez-chat.exe differs
// (Lite has no on-stream alerts).

#include <obs-module.h>
#include <obs-frontend-api.h>
#include <util/bmem.h>
#include <util/platform.h>

#include <QByteArray>
#include <QLabel>
#include <QPointer>
#include <QString>
#include <QUrl>
#include <QVBoxLayout>
#include <QWidget>

#include <string>
#include <vector>

#include "browser-panel.hpp"

#ifdef _WIN32
#include <windows.h>
#endif

OBS_DECLARE_MODULE()

#ifndef PLUGIN_VERSION
#define PLUGIN_VERSION "0.0.0-dev"
#endif

static const char *const kServer = "http://127.0.0.1:17770";

MODULE_EXPORT const char *obs_module_name(void)
{
	return "EZGG Multi-Stream Chat";
}

MODULE_EXPORT const char *obs_module_description(void)
{
	return "Twitch, Kick, YouTube, Rumble, Razo and TikTok chat and events in one dock.";
}

// ------------------------------------------------------------------ EZ Chat

#ifdef _WIN32
static HANDLE helperJob = nullptr;
static HANDLE helperProcess = nullptr;

// Starts ez-chat.exe in a job object that kills it when OBS exits, even if
// OBS crashes. If EZ Chat is already running (e.g. EZGG Live's), the new one
// sees the port taken and quits by itself; the docks use the running one.
static void start_helper()
{
	char *path = obs_module_file("ez-chat/ez-chat.exe");
	if (!path) {
		blog(LOG_WARNING, "[ezgg-chat] ez-chat.exe is missing; reinstall EZGG Multi-Stream Chat");
		return;
	}
	wchar_t *wpath = nullptr;
	os_utf8_to_wcs_ptr(path, 0, &wpath);
	bfree(path);
	if (!wpath)
		return;

	std::wstring exe(wpath);
	bfree(wpath);
	std::wstring dir = exe.substr(0, exe.find_last_of(L"\\/"));
	std::wstring cmd = L"\"" + exe + L"\"";

	helperJob = CreateJobObjectW(nullptr, nullptr);
	if (helperJob) {
		JOBOBJECT_EXTENDED_LIMIT_INFORMATION info = {};
		info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
		SetInformationJobObject(helperJob, JobObjectExtendedLimitInformation, &info, sizeof(info));
	}

	STARTUPINFOW si = {};
	si.cb = sizeof(si);
	PROCESS_INFORMATION pi = {};
	std::vector<wchar_t> cmdline(cmd.begin(), cmd.end());
	cmdline.push_back(L'\0');
	if (!CreateProcessW(exe.c_str(), cmdline.data(), nullptr, nullptr, FALSE,
			    CREATE_NO_WINDOW | CREATE_SUSPENDED, nullptr, dir.c_str(), &si, &pi)) {
		blog(LOG_WARNING, "[ezgg-chat] couldn't start ez-chat.exe (error %lu)", GetLastError());
		return;
	}
	if (helperJob && !AssignProcessToJobObject(helperJob, pi.hProcess))
		blog(LOG_INFO, "[ezgg-chat] couldn't tie ez-chat.exe to OBS (error %lu)", GetLastError());
	ResumeThread(pi.hThread);
	CloseHandle(pi.hThread);
	helperProcess = pi.hProcess;
	blog(LOG_INFO, "[ezgg-chat] started EZ Chat");
}

static void stop_helper()
{
	if (helperProcess) {
		TerminateProcess(helperProcess, 0);
		WaitForSingleObject(helperProcess, 2000);
		CloseHandle(helperProcess);
		helperProcess = nullptr;
	}
	if (helperJob) {
		CloseHandle(helperJob);
		helperJob = nullptr;
	}
}
#else
static void start_helper()
{
	blog(LOG_WARNING, "[ezgg-chat] EZ Chat only runs on Windows for now");
}
static void stop_helper() {}
#endif

// -------------------------------------------------------------------- docks

struct Dock {
	const char *id;
	const char *title;
	const char *path; // page on the EZ Chat server
	QPointer<QWidget> box;
	QPointer<QWidget> browser;
};

static Dock docks[] = {
	{"ezgg_multi_stream_chat", "EZ Chat", "/", nullptr, nullptr},
	{"ezgg_multi_stream_events", "EZ Events", "/tracker", nullptr, nullptr},
};

static QCef *cef = nullptr;
static QCefCookieManager *cookies = nullptr;

// A tiny page that waits for EZ Chat to answer and then opens the real page,
// so a dock never gets stuck on "can't connect" while EZ Chat is starting.
static std::string waiting_page(const char *path)
{
	const std::string to = std::string(kServer) + path;
	const std::string html =
		"<!doctype html><meta charset=utf-8><title>EZ Chat</title>"
		"<body style=\"margin:0;height:100vh;display:grid;place-items:center;"
		"background:#0e0e0e;color:#9a9a9a;font:13px system-ui,sans-serif\">"
		"<div id=m>Starting EZ Chat&hellip;</div><script>"
		"let n=0;(function ping(){fetch('" +
		std::string(kServer) +
		"/api/edition',{mode:'no-cors',cache:'no-store'})"
		".then(()=>location.replace('" +
		to +
		"')).catch(()=>{if(++n===30)document.getElementById('m').textContent="
		"\"EZ Chat didn't start. Restart OBS; if it still doesn't, reinstall EZGG Multi-Stream Chat.\";"
		"setTimeout(ping,500);});})();</script>";
	QByteArray enc = QUrl::toPercentEncoding(QString::fromStdString(html));
	return "data:text/html;charset=utf-8," + enc.toStdString();
}

static void add_docks()
{
	for (Dock &d : docks) {
		auto *box = new QWidget();
		box->setObjectName(d.id);
		auto *layout = new QVBoxLayout(box);
		layout->setContentsMargins(0, 0, 0, 0);
		box->setMinimumSize(200, 150);
		if (!obs_frontend_add_dock_by_id(d.id, d.title, box)) {
			blog(LOG_WARNING, "[ezgg-chat] couldn't add the %s dock", d.title);
			delete box;
			continue;
		}
		d.box = box;
	}
}

// Fills the docks once OBS's browser is ready (after OBS finished loading).
static void fill_docks()
{
	cef = obs_browser_init_panel();
	if (cef && !(cef->init_browser() && cef->wait_for_browser_init()))
		cef = nullptr;
	if (cef)
		cookies = cef->create_cookie_manager("ezgg_multi_stream_chat", true);

	for (Dock &d : docks) {
		if (!d.box)
			continue;
		QWidget *w = nullptr;
		if (cef) {
			w = cef->create_widget(d.box, waiting_page(d.path), cookies);
		} else {
			auto *label = new QLabel(QString::fromUtf8(
							 "This OBS has no built-in browser, so EZ Chat can't show here.\n"
							 "Open %1%2 in your web browser instead.")
							 .arg(kServer, d.path),
						 d.box);
			label->setWordWrap(true);
			label->setTextInteractionFlags(Qt::TextSelectableByMouse);
			label->setMargin(10);
			w = label;
		}
		d.box->layout()->addWidget(w);
		d.browser = w;
	}
}

// Browser widgets must go before OBS shuts its browser down.
static void clear_docks()
{
	for (Dock &d : docks) {
		if (d.browser) {
			delete d.browser.data();
			d.browser = nullptr;
		}
	}
	if (cookies) {
		delete cookies;
		cookies = nullptr;
	}
}

static void on_frontend_event(enum obs_frontend_event event, void *)
{
	switch (event) {
	case OBS_FRONTEND_EVENT_FINISHED_LOADING:
		fill_docks();
		break;
	case OBS_FRONTEND_EVENT_EXIT:
		clear_docks();
		break;
	default:
		break;
	}
}

// ------------------------------------------------------------------- module

bool obs_module_load(void)
{
	blog(LOG_INFO, "[ezgg-chat] EZGG Multi-Stream Chat %s", PLUGIN_VERSION);
	start_helper();
	add_docks();
	obs_frontend_add_event_callback(on_frontend_event, nullptr);
	return true;
}

void obs_module_unload(void)
{
	obs_frontend_remove_event_callback(on_frontend_event, nullptr);
	stop_helper();
}
