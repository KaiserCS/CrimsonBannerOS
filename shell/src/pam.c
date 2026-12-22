// SPDX-License-Identifier: GPL-3.0-or-later
// The lock screen's password check through PAM (Linux-PAM's libpam, the system's sign-in library), as screen lockers
// do it and as the C# shell's SystemAuth.cs did: whatever the system's sign-in accepts unlocks the screen. libpam is
// loaded when it's first needed, so the desktop builds without its headers and still runs where it's missing (then
// the answer is "unavailable" and the screen stays locked). A non-root user's password is
// checked by the system's setuid helper (unix_chkpwd), so the desktop never reads the password database.
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>

/* Linux-PAM's ABI (security/pam_appl.h), which has been stable for decades */
struct pam_message { int msg_style; const char *msg; };
struct pam_response { char *resp; int resp_retcode; };
struct pam_conv {
	int (*conv)(int num_msg, const struct pam_message **msg, struct pam_response **resp, void *appdata_ptr);
	void *appdata_ptr;
};
enum {
	PAM_SUCCESS = 0, PAM_PERM_DENIED = 6, PAM_AUTH_ERR = 7, PAM_CRED_INSUFFICIENT = 8, PAM_USER_UNKNOWN = 10,
	PAM_MAXTRIES = 11, PAM_ACCT_EXPIRED = 13, PAM_BUF_ERR = 5,
	PAM_PROMPT_ECHO_OFF = 1, PAM_PROMPT_ECHO_ON = 2,
};

static int answer(int n, const struct pam_message **msg, struct pam_response **resp, void *data)
{
	if (n <= 0) return PAM_BUF_ERR;
	struct pam_response *r = calloc((size_t)n, sizeof *r);
	if (!r) return PAM_BUF_ERR;
	for (int i = 0; i < n; i++) {
		int style = msg[i]->msg_style;
		/* the password for every question PAM asks; messages it shows are left unanswered */
		if (style == PAM_PROMPT_ECHO_OFF || style == PAM_PROMPT_ECHO_ON) {
			r[i].resp = strdup((const char *)data);
			if (!r[i].resp) {
				for (int j = 0; j < i; j++) free(r[j].resp);
				free(r);
				return PAM_BUF_ERR;
			}
		}
	}
	*resp = r;
	return PAM_SUCCESS;
}

/* whether libpam is here at all, so Settings can say which password the lock screen takes */
int crimson_pam_available(void)
{
	void *lib = dlopen("libpam.so.0", RTLD_NOW | RTLD_LOCAL);
	if (!lib) return 0;
	dlclose(lib);
	return 1;
}

/* 0: accepted, 1: refused, 2: PAM couldn't say (missing, misconfigured) */
int crimson_pam_check(const char *service, const char *user, const char *password)
{
	void *lib = dlopen("libpam.so.0", RTLD_NOW | RTLD_LOCAL);
	if (!lib) return 2;
	int (*start)(const char *, const char *, const struct pam_conv *, void **) = (int (*)(const char *, const char *, const struct pam_conv *, void **))dlsym(lib, "pam_start");
	int (*authenticate)(void *, int) = (int (*)(void *, int))dlsym(lib, "pam_authenticate");
	int (*acct_mgmt)(void *, int) = (int (*)(void *, int))dlsym(lib, "pam_acct_mgmt");
	int (*end)(void *, int) = (int (*)(void *, int))dlsym(lib, "pam_end");
	if (!start || !authenticate || !acct_mgmt || !end) { dlclose(lib); return 2; }
	struct pam_conv conv = { answer, (void *)password };
	void *handle = NULL;
	int rc = start(service, user, &conv, &handle);
	if (rc != PAM_SUCCESS) { dlclose(lib); return 2; }
	rc = authenticate(handle, 0x0001); /* Linux-PAM PAM_DISALLOW_NULL_AUTHTOK */
	if (rc == PAM_SUCCESS) rc = acct_mgmt(handle, 0);
	end(handle, rc);
	dlclose(lib);
	if (rc == PAM_SUCCESS) return 0;
	return rc == PAM_AUTH_ERR || rc == PAM_USER_UNKNOWN || rc == PAM_MAXTRIES || rc == PAM_ACCT_EXPIRED
		|| rc == PAM_PERM_DENIED || rc == PAM_CRED_INSUFFICIENT ? 1 : 2;
}
