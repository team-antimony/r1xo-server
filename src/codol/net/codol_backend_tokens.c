/* Clean-room async consumable token & match-report HTTP client for r1xo-server.
 *
 * Uses a single background worker thread and fixed-size ring queues so the
 * 20 Hz server frame never blocks on socket I/O. When codol_backendUrl is empty
 * (offline/local sandbox mode), operations fall back cleanly to
 * codol_backendOfflineTokens without requiring a running HTTP service.
 *
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_backend_tokens.h"
#include "qcommon.h"
#include "qcommon_io.h"
#include "cvar.h"
#include "server.h"
#include "g_shared.h"
#include "scr_vm.h"
#include "cscr_stringlist.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#endif

#define BT_MAX_QUEUE       64
#define BT_TX_KEY_SIZE     64
#define BT_URL_SIZE        256
#define BT_BODY_SIZE       65536
#define BT_RESP_SIZE       32768
#define BT_MAX_CACHE_ITEMS 8

typedef enum {
    BT_REQ_NONE = 0,
    BT_REQ_FETCH_ENTITLEMENTS,
    BT_REQ_CONSUME,
    BT_REQ_REFUND,
    BT_REQ_MATCH_REPORT
} bt_req_kind_t;

typedef struct {
    int used;
    bt_req_kind_t kind;
    unsigned client;
    uint64_t uid;
    int item_id;
    int qty;
    int request_id;
    char tx_key[BT_TX_KEY_SIZE];
    char report_id[64];
    char *body;      /* allocated only for BT_REQ_MATCH_REPORT */
    size_t body_len;
} bt_req_t;

typedef struct {
    int used;
    bt_req_kind_t kind;
    unsigned client;
    uint64_t uid;
    int item_id;
    int request_id;
    int ok;
    int remaining;
    char tx_key[BT_TX_KEY_SIZE];
    int counts[BT_MAX_CACHE_ITEMS];
} bt_resp_t;

typedef struct {
    uint64_t uid;
    int counts[BT_MAX_CACHE_ITEMS];
    int cache_valid;
    int respawn_used;
    int team_revive_used;
    int ammo_refill_used;
    int repair_kit_used;
} bt_client_t;

static const int bt_tracked_items[BT_MAX_CACHE_ITEMS] = {
    CODOL_ITEM_RESPAWN_TOKEN,
    CODOL_ITEM_RENAME_CARD,
    CODOL_ITEM_REPAIR_KIT,
    CODOL_ITEM_TEAM_REVIVE,
    CODOL_ITEM_AMMO_REFILL,
    CODOL_ITEM_SUPPLY_BASIC,
    CODOL_ITEM_SUPPLY_ADVANCED,
    0
};

static cvar_t *cv_backend_url = NULL;
static cvar_t *cv_backend_secret = NULL;
static cvar_t *cv_backend_timeout_ms = NULL;
static cvar_t *cv_backend_offline_tokens = NULL;

static bt_client_t bt_clients[MAX_CLIENTS];
static bt_req_t bt_req_q[BT_MAX_QUEUE];
static bt_resp_t bt_resp_q[BT_MAX_QUEUE];
static int bt_req_head = 0, bt_req_tail = 0;
static int bt_resp_head = 0, bt_resp_tail = 0;
static int bt_next_req_id = 1;
static unsigned bt_match_seq = 0;
static unsigned bt_match_id = 0;
static int bt_initialized = 0;

#ifdef _WIN32
static CRITICAL_SECTION bt_lock;
static HANDLE bt_event = NULL;
static HANDLE bt_thread = NULL;
static volatile LONG bt_stop = 0;
#endif

static int item_slot(int item_id)
{
    int i;
    for (i = 0; i < BT_MAX_CACHE_ITEMS; ++i) {
        if (bt_tracked_items[i] == item_id && item_id != 0)
            return i;
    }
    return -1;
}

static void record_usage(unsigned client, int item_id, int delta)
{
    if (client >= MAX_CLIENTS) return;
    if (item_id == CODOL_ITEM_RESPAWN_TOKEN) {
        bt_clients[client].respawn_used += delta;
        if (bt_clients[client].respawn_used < 0) bt_clients[client].respawn_used = 0;
    } else if (item_id == CODOL_ITEM_TEAM_REVIVE) {
        bt_clients[client].team_revive_used += delta;
        if (bt_clients[client].team_revive_used < 0) bt_clients[client].team_revive_used = 0;
    } else if (item_id == CODOL_ITEM_AMMO_REFILL) {
        bt_clients[client].ammo_refill_used += delta;
        if (bt_clients[client].ammo_refill_used < 0) bt_clients[client].ammo_refill_used = 0;
    } else if (item_id == CODOL_ITEM_REPAIR_KIT) {
        bt_clients[client].repair_kit_used += delta;
        if (bt_clients[client].repair_kit_used < 0) bt_clients[client].repair_kit_used = 0;
    }
}

static int backend_enabled(void)
{
    return cv_backend_url && cv_backend_url->string && cv_backend_url->string[0] != '\0';
}

/* Minimal URL parser supporting http://host[:port][/base] */
static int parse_http_url(const char *url, char *host, size_t host_cap,
                          int *port_out, char *base_path, size_t path_cap)
{
    const char *p, *slash, *colon;
    size_t hlen;
    if (!url || strncmp(url, "http://", 7) != 0) return 0;
    p = url + 7;
    slash = strchr(p, '/');
    if (slash) {
        size_t plen = strlen(slash);
        if (plen >= path_cap) return 0;
        memcpy(base_path, slash, plen + 1);
        while (plen > 0 && base_path[plen - 1] == '/') base_path[--plen] = '\0';
    } else {
        base_path[0] = '\0';
    }
    colon = strchr(p, ':');
    if (colon && (!slash || colon < slash)) {
        hlen = (size_t)(colon - p);
        *port_out = atoi(colon + 1);
    } else {
        hlen = slash ? (size_t)(slash - p) : strlen(p);
        *port_out = 80;
    }
    if (hlen == 0 || hlen >= host_cap || *port_out <= 0 || *port_out > 65535) return 0;
    memcpy(host, p, hlen);
    host[hlen] = '\0';
    return 1;
}

static int json_find_int(const char *json, const char *key, int *out)
{
    char needle[64];
    const char *p;
    if (!json || !key || !out) return 0;
    snprintf(needle, sizeof(needle), "\"%s\"", key);
    p = strstr(json, needle);
    if (!p) return 0;
    p += strlen(needle);
    while (*p == ' ' || *p == '\t' || *p == ':') ++p;
    if (*p == '-' || (*p >= '0' && *p <= '9')) {
        *out = atoi(p);
        return 1;
    }
    return 0;
}

static int json_find_bool(const char *json, const char *key, int *out)
{
    char needle[64];
    const char *p;
    if (!json || !key || !out) return 0;
    snprintf(needle, sizeof(needle), "\"%s\"", key);
    p = strstr(json, needle);
    if (!p) return 0;
    p += strlen(needle);
    while (*p == ' ' || *p == '\t' || *p == ':') ++p;
    if (strncmp(p, "true", 4) == 0) { *out = 1; return 1; }
    if (strncmp(p, "false", 5) == 0) { *out = 0; return 1; }
    return 0;
}

#ifdef _WIN32
static int http_do_request(const char *method, const char *path,
                           const char *body, size_t body_len,
                           char *resp_buf, size_t resp_cap, int *status_out)
{
    char host[128], base[128], header[1024], port_str[16];
    int port = 80, ok = 0, timeout_ms = 2000;
    struct addrinfo hints, *res = NULL;
    SOCKET sock = INVALID_SOCKET;
    DWORD tv;
    size_t total = 0;
    const char *secret;

    if (!cv_backend_url || !parse_http_url(cv_backend_url->string, host, sizeof(host), &port, base, sizeof(base)))
        return 0;
    if (cv_backend_timeout_ms && cv_backend_timeout_ms->integer > 100)
        timeout_ms = cv_backend_timeout_ms->integer;
    if (timeout_ms > 5000) timeout_ms = 5000;
    secret = (cv_backend_secret && cv_backend_secret->string) ? cv_backend_secret->string : "";

    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_STREAM;
    snprintf(port_str, sizeof(port_str), "%d", port);
    if (getaddrinfo(host, port_str, &hints, &res) != 0 || !res)
        return 0;

    sock = socket(res->ai_family, res->ai_socktype, res->ai_protocol);
    if (sock == INVALID_SOCKET) {
        freeaddrinfo(res);
        return 0;
    }
    tv = (DWORD)timeout_ms;
    setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, (const char *)&tv, sizeof(tv));
    setsockopt(sock, SOL_SOCKET, SO_SNDTIMEO, (const char *)&tv, sizeof(tv));

    if (connect(sock, res->ai_addr, (int)res->ai_addrlen) == 0) {
        int hlen = snprintf(header, sizeof(header),
            "%s %s%s HTTP/1.1\r\n"
            "Host: %s:%d\r\n"
            "Content-Type: application/json\r\n"
            "Content-Length: %u\r\n"
            "%s%s%s"
            "Connection: close\r\n\r\n",
            method, base, path, host, port, (unsigned)body_len,
            secret[0] ? "X-R1-Token: " : "",
            secret[0] ? secret : "",
            secret[0] ? "\r\n" : "");
        if (hlen > 0 && (size_t)hlen < sizeof(header)) {
            int sent = send(sock, header, hlen, 0);
            if (sent == hlen && (body_len == 0 || send(sock, body, (int)body_len, 0) == (int)body_len)) {
                while (total + 1 < resp_cap) {
                    int n = recv(sock, resp_buf + total, (int)(resp_cap - total - 1), 0);
                    if (n <= 0) break;
                    total += (size_t)n;
                }
                resp_buf[total] = '\0';
                if (total >= 12 && strncmp(resp_buf, "HTTP/1.", 7) == 0) {
                    const char *sp = strchr(resp_buf, ' ');
                    if (sp && status_out) *status_out = atoi(sp + 1);
                    ok = 1;
                }
            }
        }
    }
    closesocket(sock);
    freeaddrinfo(res);
    return ok;
}

static void push_resp(const bt_resp_t *r)
{
    EnterCriticalSection(&bt_lock);
    if (!bt_resp_q[bt_resp_tail].used) {
        bt_resp_q[bt_resp_tail] = *r;
        bt_resp_q[bt_resp_tail].used = 1;
        bt_resp_tail = (bt_resp_tail + 1) % BT_MAX_QUEUE;
    }
    LeaveCriticalSection(&bt_lock);
}

static DWORD WINAPI bt_worker_proc(LPVOID param)
{
    static char resp_buf[BT_RESP_SIZE];
    char path[256], body[512];
    (void)param;
    while (!InterlockedCompareExchange(&bt_stop, 0, 0)) {
        bt_req_t req;
        int have = 0;
        EnterCriticalSection(&bt_lock);
        if (bt_req_q[bt_req_head].used) {
            req = bt_req_q[bt_req_head];
            bt_req_q[bt_req_head].used = 0;
            bt_req_q[bt_req_head].body = NULL;
            bt_req_head = (bt_req_head + 1) % BT_MAX_QUEUE;
            have = 1;
        }
        LeaveCriticalSection(&bt_lock);

        if (!have) {
            WaitForSingleObject(bt_event, 100);
            continue;
        }

        if (req.kind == BT_REQ_MATCH_REPORT) {
            int status = 0;
            if (req.body && req.body_len > 0) {
                http_do_request("POST", "/v1/match-reports", req.body, req.body_len,
                                resp_buf, sizeof(resp_buf), &status);
            }
            if (req.body) free(req.body);
            continue;
        }

        {
            bt_resp_t resp;
            int status = 0;
            const char *json = NULL;
            memset(&resp, 0, sizeof(resp));
            resp.kind = req.kind;
            resp.client = req.client;
            resp.uid = req.uid;
            resp.item_id = req.item_id;
            resp.request_id = req.request_id;
            memcpy(resp.tx_key, req.tx_key, sizeof(resp.tx_key));

            if (req.kind == BT_REQ_FETCH_ENTITLEMENTS) {
                snprintf(path, sizeof(path), "/v1/players/%llu/entitlements",
                         (unsigned long long)req.uid);
                if (http_do_request("GET", path, "", 0, resp_buf, sizeof(resp_buf), &status) &&
                    status == 200) {
                    json = strstr(resp_buf, "\r\n\r\n");
                    if (json) {
                        const char *p = json + 4;
                        resp.ok = 1;
                        while ((p = strstr(p, "\"item_id\"")) != NULL) {
                            int id = 0, qty = 0, s;
                            if (json_find_int(p, "item_id", &id) && json_find_int(p, "quantity", &qty)) {
                                s = item_slot(id);
                                if (s >= 0) resp.counts[s] = qty;
                            }
                            p += 9;
                        }
                    }
                }
            } else if (req.kind == BT_REQ_CONSUME) {
                int blen = snprintf(body, sizeof(body),
                    "{\"user_id\":%llu,\"item_id\":%d,\"qty\":%d,\"tx_key\":\"%s\",\"match_id\":\"m%u\"}",
                    (unsigned long long)req.uid, req.item_id, req.qty, req.tx_key, bt_match_id);
                if (blen > 0 && http_do_request("POST", "/v1/consumables/consume",
                                                body, (size_t)blen, resp_buf, sizeof(resp_buf), &status)) {
                    json = strstr(resp_buf, "\r\n\r\n");
                    if (status == 200 && json) {
                        int ok_val = 0;
                        json_find_bool(json + 4, "ok", &ok_val);
                        resp.ok = ok_val;
                        json_find_int(json + 4, "remaining", &resp.remaining);
                    }
                }
            } else if (req.kind == BT_REQ_REFUND) {
                int blen = snprintf(body, sizeof(body),
                    "{\"user_id\":%llu,\"tx_key\":\"%s\"}",
                    (unsigned long long)req.uid, req.tx_key);
                if (blen > 0 && http_do_request("POST", "/v1/consumables/refund",
                                                body, (size_t)blen, resp_buf, sizeof(resp_buf), &status)) {
                    json = strstr(resp_buf, "\r\n\r\n");
                    if (status == 200 && json) {
                        int ok_val = 0;
                        json_find_bool(json + 4, "ok", &ok_val);
                        resp.ok = ok_val;
                        json_find_int(json + 4, "remaining", &resp.remaining);
                    }
                }
            }
            push_resp(&resp);
        }
    }
    return 0;
}

static int enqueue_req(const bt_req_t *req)
{
    int queued = 0;
    if (!bt_initialized) CODOL_BackendTokensInit();
    EnterCriticalSection(&bt_lock);
    if (!bt_req_q[bt_req_tail].used) {
        bt_req_q[bt_req_tail] = *req;
        bt_req_q[bt_req_tail].used = 1;
        bt_req_tail = (bt_req_tail + 1) % BT_MAX_QUEUE;
        queued = 1;
    }
    LeaveCriticalSection(&bt_lock);
    if (queued && bt_event) SetEvent(bt_event);
    return queued;
}
#endif

void CODOL_BackendTokensInit(void)
{
    if (bt_initialized) return;
    cv_backend_url = Cvar_RegisterString("codol_backendUrl", "", CVAR_ARCHIVE,
        "Optional r1xo economy HTTP API base URL (empty = offline sandbox fallback)");
    cv_backend_secret = Cvar_RegisterString("codol_backendSecret", "", CVAR_ARCHIVE,
        "Optional shared X-R1-Token secret for codol_backendUrl");
    cv_backend_timeout_ms = Cvar_RegisterInt("codol_backendTimeoutMs", 2000, 100, 5000, CVAR_ARCHIVE,
        "HTTP timeout in milliseconds for async economy backend calls");
    cv_backend_offline_tokens = Cvar_RegisterInt("codol_backendOfflineTokens", 99, 0, 999, CVAR_ARCHIVE,
        "Default consumable token count when codol_backendUrl is empty");
    memset(bt_clients, 0, sizeof(bt_clients));
    memset(bt_req_q, 0, sizeof(bt_req_q));
    memset(bt_resp_q, 0, sizeof(bt_resp_q));
    bt_match_id = (unsigned)Com_GetRealtime();
#ifdef _WIN32
    InitializeCriticalSection(&bt_lock);
    bt_event = CreateEventA(NULL, FALSE, FALSE, NULL);
    InterlockedExchange(&bt_stop, 0);
    bt_thread = CreateThread(NULL, 0, bt_worker_proc, NULL, 0, NULL);
#endif
    bt_initialized = 1;
}

void CODOL_BackendTokensShutdown(void)
{
    if (!bt_initialized) return;
#ifdef _WIN32
    InterlockedExchange(&bt_stop, 1);
    if (bt_event) SetEvent(bt_event);
    if (bt_thread) {
        WaitForSingleObject(bt_thread, 2000);
        CloseHandle(bt_thread);
        bt_thread = NULL;
    }
    if (bt_event) { CloseHandle(bt_event); bt_event = NULL; }
    DeleteCriticalSection(&bt_lock);
#endif
    bt_initialized = 0;
}

void CODOL_BackendTokensClientAttached(unsigned client, uint64_t uid)
{
    if (!bt_initialized) CODOL_BackendTokensInit();
    if (client >= MAX_CLIENTS) return;
    memset(&bt_clients[client], 0, sizeof(bt_clients[client]));
    bt_clients[client].uid = uid;
#ifdef _WIN32
    if (backend_enabled() && uid != 0) {
        bt_req_t req;
        memset(&req, 0, sizeof(req));
        req.kind = BT_REQ_FETCH_ENTITLEMENTS;
        req.client = client;
        req.uid = uid;
        enqueue_req(&req);
    }
#endif
}

void CODOL_BackendTokensClientDropped(unsigned client)
{
    if (client >= MAX_CLIENTS) return;
    memset(&bt_clients[client], 0, sizeof(bt_clients[client]));
}

int CODOL_BackendTokensPostMatchReport(const char *json_body, size_t json_len, const char *report_id)
{
    if (!bt_initialized) CODOL_BackendTokensInit();
    if (!backend_enabled() || !json_body || json_len == 0 || json_len > BT_BODY_SIZE) return 0;
#ifdef _WIN32
    {
        bt_req_t req;
        char *copy = (char *)malloc(json_len + 1);
        if (!copy) return 0;
        memcpy(copy, json_body, json_len);
        copy[json_len] = '\0';
        memset(&req, 0, sizeof(req));
        req.kind = BT_REQ_MATCH_REPORT;
        req.body = copy;
        req.body_len = json_len;
        if (report_id) Q_strncpyz(req.report_id, report_id, sizeof(req.report_id));
        if (!enqueue_req(&req)) {
            free(copy);
            return 0;
        }
        return 1;
    }
#else
    (void)report_id;
    return 0;
#endif
}

void CODOL_BackendTokensUsageCounts(unsigned client, int *respawn_used, int *team_revive_used,
                                    int *ammo_refill_used, int *repair_kit_used)
{
    if (client >= MAX_CLIENTS) {
        if (respawn_used) *respawn_used = 0;
        if (team_revive_used) *team_revive_used = 0;
        if (ammo_refill_used) *ammo_refill_used = 0;
        if (repair_kit_used) *repair_kit_used = 0;
        return;
    }
    if (respawn_used) *respawn_used = bt_clients[client].respawn_used;
    if (team_revive_used) *team_revive_used = bt_clients[client].team_revive_used;
    if (ammo_refill_used) *ammo_refill_used = bt_clients[client].ammo_refill_used;
    if (repair_kit_used) *repair_kit_used = bt_clients[client].repair_kit_used;
}

void CODOL_BackendTokensResetUsage(unsigned client)
{
    if (client >= MAX_CLIENTS) return;
    bt_clients[client].respawn_used = 0;
    bt_clients[client].team_revive_used = 0;
    bt_clients[client].ammo_refill_used = 0;
    bt_clients[client].repair_kit_used = 0;
}

void CODOL_BackendTokensResetAllUsage(void)
{
    unsigned i;
    for (i = 0; i < MAX_CLIENTS; ++i) CODOL_BackendTokensResetUsage(i);
}

int CODOL_BackendTokensGetCount(unsigned client, int item_id)
{
    int slot;
    if (client >= MAX_CLIENTS) return 0;
    if (!bt_initialized) CODOL_BackendTokensInit();
    slot = item_slot(item_id);
    if (!backend_enabled() || bt_clients[client].uid == 0) {
        int def_val = cv_backend_offline_tokens ? cv_backend_offline_tokens->integer : 99;
        if (slot >= 0 && bt_clients[client].cache_valid)
            return bt_clients[client].counts[slot];
        return def_val;
    }
    if (slot >= 0 && bt_clients[client].cache_valid)
        return bt_clients[client].counts[slot];
    return 0;
}

int CODOL_BackendTokensConsumeImmediate(unsigned client, int item_id, int qty, const char *tag)
{
    int slot;
    char tx_key[BT_TX_KEY_SIZE];
    if (client >= MAX_CLIENTS || qty <= 0 || qty > 100) return 0;
    if (!bt_initialized) CODOL_BackendTokensInit();
    slot = item_slot(item_id);
    if (!backend_enabled() || bt_clients[client].uid == 0) {
        int def_val = cv_backend_offline_tokens ? cv_backend_offline_tokens->integer : 99;
        if (slot >= 0) {
            if (!bt_clients[client].cache_valid) {
                int i;
                for (i = 0; i < BT_MAX_CACHE_ITEMS; ++i)
                    bt_clients[client].counts[i] = def_val;
                bt_clients[client].cache_valid = 1;
            }
            if (bt_clients[client].counts[slot] < qty)
                return 0;
            bt_clients[client].counts[slot] -= qty;
        }
        record_usage(client, item_id, qty);
        return 1;
    }
    if (slot < 0 || !bt_clients[client].cache_valid || bt_clients[client].counts[slot] < qty)
        return 0;
    bt_clients[client].counts[slot] -= qty;
    record_usage(client, item_id, qty);
#ifdef _WIN32
    {
        bt_req_t req;
        snprintf(tx_key, sizeof(tx_key), "m%u:%llu:%u:%s",
                 bt_match_id, (unsigned long long)bt_clients[client].uid,
                 ++bt_match_seq, (tag && *tag) ? tag : "tok");
        memset(&req, 0, sizeof(req));
        req.kind = BT_REQ_CONSUME;
        req.client = client;
        req.uid = bt_clients[client].uid;
        req.item_id = item_id;
        req.qty = qty;
        req.request_id = bt_next_req_id++;
        Q_strncpyz(req.tx_key, tx_key, sizeof(req.tx_key));
        enqueue_req(&req);
    }
#else
    (void)tx_key;
#endif
    return 1;
}

static void notify_token_result(unsigned client, int request_id, int ok, int remaining, const char *tx_key)
{
    unsigned notify;
    if (client >= MAX_CLIENTS || !g_entities[client].r.inuse || !g_entities[client].client)
        return;
    Scr_AddString(tx_key ? tx_key : "");
    Scr_AddInt(remaining);
    Scr_AddInt(ok);
    Scr_AddInt(request_id);
    notify = SL_GetString("codol_token_result", 0);
    Scr_Notify(&g_entities[client], (unsigned short)notify, 4);
    SL_RemoveRefToString(notify);
}

void CODOL_BackendTokensPump(void)
{
    if (!bt_initialized) return;
#ifdef _WIN32
    for (;;) {
        bt_resp_t resp;
        int have = 0;
        EnterCriticalSection(&bt_lock);
        if (bt_resp_q[bt_resp_head].used) {
            resp = bt_resp_q[bt_resp_head];
            bt_resp_q[bt_resp_head].used = 0;
            bt_resp_head = (bt_resp_head + 1) % BT_MAX_QUEUE;
            have = 1;
        }
        LeaveCriticalSection(&bt_lock);
        if (!have) break;
        if (resp.client >= MAX_CLIENTS || bt_clients[resp.client].uid != resp.uid) continue;
        if (resp.kind == BT_REQ_FETCH_ENTITLEMENTS) {
            if (resp.ok) {
                memcpy(bt_clients[resp.client].counts, resp.counts, sizeof(resp.counts));
                bt_clients[resp.client].cache_valid = 1;
            }
        } else if (resp.kind == BT_REQ_CONSUME) {
            int s = item_slot(resp.item_id);
            if (resp.ok && s >= 0) {
                bt_clients[resp.client].counts[s] = resp.remaining;
                bt_clients[resp.client].cache_valid = 1;
                record_usage(resp.client, resp.item_id, 1);
            }
            notify_token_result(resp.client, resp.request_id, resp.ok, resp.remaining, resp.tx_key);
        } else if (resp.kind == BT_REQ_REFUND) {
            int s = item_slot(resp.item_id);
            if (resp.ok && s >= 0) {
                bt_clients[resp.client].counts[s] = resp.remaining;
                record_usage(resp.client, resp.item_id, -1);
            }
            notify_token_result(resp.client, resp.request_id, resp.ok, resp.remaining, resp.tx_key);
        }
    }
#endif
}

/* ------------------------------------------------------------------------- */
/* GSC Player Methods                                                        */
/* ------------------------------------------------------------------------- */

static int require_player(scr_entref_t ref, const char *name)
{
    if (ref.classnum || ref.entnum >= MAX_CLIENTS || !g_entities[ref.entnum].client ||
        !g_entities[ref.entnum].r.inuse) {
        Scr_Error(name);
        return -1;
    }
    return (int)ref.entnum;
}

void CODOL_Scr_GetTokenCount(scr_entref_t ref)
{
    int client = require_player(ref, "codol_getTokenCount: entity must be a player entity");
    int item_id, slot;
    if (client < 0) return;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("codol_getTokenCount requires an item_id");
        return;
    }
    item_id = Scr_GetInt(0);
    if (!bt_initialized) CODOL_BackendTokensInit();
    if (!backend_enabled()) {
        int def_val = cv_backend_offline_tokens ? cv_backend_offline_tokens->integer : 99;
        slot = item_slot(item_id);
        if (slot >= 0 && bt_clients[client].cache_valid) {
            Scr_AddInt(bt_clients[client].counts[slot]);
        } else {
            Scr_AddInt(def_val);
        }
        return;
    }
    slot = item_slot(item_id);
    if (slot >= 0 && bt_clients[client].cache_valid) {
        Scr_AddInt(bt_clients[client].counts[slot]);
    } else {
        Scr_AddInt(0);
    }
}

void CODOL_Scr_ConsumeToken(scr_entref_t ref)
{
    int client = require_player(ref, "codol_consumeToken: entity must be a player entity");
    int item_id, qty, req_id, slot;
    const char *tag;
    char tx_key[BT_TX_KEY_SIZE];
    if (client < 0) return;
    if (Scr_GetNumParam() != 3) {
        Scr_Error("codol_consumeToken requires (item_id, qty, tag)");
        return;
    }
    item_id = Scr_GetInt(0);
    qty = Scr_GetInt(1);
    tag = Scr_GetString(2);
    if (qty <= 0 || qty > 100) {
        Scr_AddInt(0);
        return;
    }
    if (!bt_initialized) CODOL_BackendTokensInit();
    req_id = bt_next_req_id++;
    snprintf(tx_key, sizeof(tx_key), "m%u:%llu:%u:%s",
             bt_match_id, (unsigned long long)bt_clients[client].uid,
             ++bt_match_seq, (tag && *tag) ? tag : "tok");

    if (!backend_enabled() || bt_clients[client].uid == 0) {
        int def_val = cv_backend_offline_tokens ? cv_backend_offline_tokens->integer : 99;
        int remaining = def_val;
        slot = item_slot(item_id);
        if (slot >= 0) {
            if (!bt_clients[client].cache_valid) {
                int i;
                for (i = 0; i < BT_MAX_CACHE_ITEMS; ++i)
                    bt_clients[client].counts[i] = def_val;
                bt_clients[client].cache_valid = 1;
            }
            if (bt_clients[client].counts[slot] < qty) {
                Scr_AddInt(0);
                return;
            }
            bt_clients[client].counts[slot] -= qty;
            remaining = bt_clients[client].counts[slot];
        }
        record_usage((unsigned)client, item_id, qty);
#ifdef _WIN32
        {
            bt_resp_t resp;
            memset(&resp, 0, sizeof(resp));
            resp.kind = BT_REQ_CONSUME;
            resp.client = (unsigned)client;
            resp.uid = bt_clients[client].uid;
            resp.item_id = item_id;
            resp.request_id = req_id;
            resp.ok = 1;
            resp.remaining = remaining;
            Q_strncpyz(resp.tx_key, tx_key, sizeof(resp.tx_key));
            /* Defer delivery via bt_resp_q so GSC enters waittill before notify fires. */
            push_resp(&resp);
        }
#else
        (void)remaining;
#endif
        Scr_AddInt(req_id);
        return;
    }
#ifdef _WIN32
    {
        bt_req_t req;
        memset(&req, 0, sizeof(req));
        req.kind = BT_REQ_CONSUME;
        req.client = (unsigned)client;
        req.uid = bt_clients[client].uid;
        req.item_id = item_id;
        req.qty = qty;
        req.request_id = req_id;
        Q_strncpyz(req.tx_key, tx_key, sizeof(req.tx_key));
        if (!enqueue_req(&req)) {
            Scr_AddInt(0);
            return;
        }
        Scr_AddInt(req_id);
    }
#else
    Scr_AddInt(0);
#endif
}

void CODOL_Scr_RefundToken(scr_entref_t ref)
{
    int client = require_player(ref, "codol_refundToken: entity must be a player entity");
    const char *tx_key;
    if (client < 0) return;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("codol_refundToken requires (tx_key)");
        return;
    }
    tx_key = Scr_GetString(0);
    if (!tx_key || !*tx_key) {
        Scr_AddInt(0);
        return;
    }
    if (!bt_initialized) CODOL_BackendTokensInit();
    if (!backend_enabled() || bt_clients[client].uid == 0) {
        Scr_AddInt(1);
        return;
    }
#ifdef _WIN32
    {
        bt_req_t req;
        memset(&req, 0, sizeof(req));
        req.kind = BT_REQ_REFUND;
        req.client = (unsigned)client;
        req.uid = bt_clients[client].uid;
        req.request_id = bt_next_req_id++;
        Q_strncpyz(req.tx_key, tx_key, sizeof(req.tx_key));
        Scr_AddInt(enqueue_req(&req));
    }
#else
    Scr_AddInt(0);
#endif
}
