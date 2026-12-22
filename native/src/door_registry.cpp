// open_access_doors.asi: lists every door the game has registered, for Open Access (open_access.luau).
//
// The game keeps all registered doors in one hash map (build 930.048.020 / 1.0.2.1; evidence in
// research/open-all-interiors/README.md). Every door native finds its door there through 00686700:
//   - group count u32 at image +0x7c22880, groups at image +0x7c22888: 0x110 bytes per group = 16 control bytes,
//     then 16 entries of { u64 door handle, u64 door object } (control byte < 0x80 = a full slot).
//   - a reader/writer lock word at image +0x7c22980: 00686700 takes a read lock with a compare-exchange of +1
//     while no writer bits (& 0x1ff0000) are set, and releases it through 00323580(&lock).
// The door handle is the u64 the OBJECT:: door natives take, so the Luau script unlocks each door through the
// same natives it already uses (a handle that is gone by then finds nothing in the game's own lookup).
//
// This plugin only reads: on "open_access:doors_request" it takes the read lock the way 00686700 does (or, when
// a writer holds or waits for it, answers busy and does not wait), copies the handles, releases the lock through
// the game's 00323580 and sends them in parts as "open_access:doors" events (JSON, under the host's 32 KiB limit):
//   { "seq": n, "part": i, "parts": k, "total": doors, "groups": g, "handles": "<16 hex digits per door>" }
// The handles of a part are one string (16 upper-case hex digits each, no separator): the VISE Luau host drops
// an event whose JSON has more than 512 values (plugins/luau/src/storage.hpp max_data_nodes; 1.0.1 sent one
// string per door and every part was dropped) or a string over 16 KiB (max_data_string_bytes).
//   { "seq": n, "busy": true } or { "seq": n, "error": "..." }
// Every code range it relies on is compared with the running image first; any difference = the plugin stays off.
//
// 1.0.3: only the doors whose game object is loaded (near the player) are listed. Why (1.0.2.1 code, 2026-12-21):
//   - the map's value is the door's CDoorSystemData record (017ca6d0 reads it through 00686700); the records come
//     from one pool (pointer at image +0x7c22df0, capacity u32 +0xc, used u32 +0x10: 0135ef45), 1250 records of
//     0x130 bytes on the owner's PC (2.5 x the size of the pool at +0x99aadf0, gameconfig "CDoorSystemData");
//   - a record is reused only when its byte +0x22 is 0 (0135efae: cmp byte [r9+rbx+0x22], 0); bit 0x1 = the door
//     object is linked (00fe5c6f: mov [rsi+0x2c], ecx; or byte [rsi+0x22], 1), bit 0x2 = a script owns a request
//     on it (017ca6d0, set by every OBJECT:: door request through 017ca600 -> 017ca630, cleared only when the
//     owning script's resources go: 01453580);
//   - with no record reusable the pool's allocator stops the game with int3 at 0135f098 (the owner's crashes of
//     2026-12-20 21:26 and 2026-12-21 03:45, both after 1.0.2 sent every registered door to the script).
//   Listing every registered door made the script request (and own) every record. Now it gets only the doors whose
//   record has bit 0x1, the ones loaded around the player, and the answer also counts the records: registered,
//   near, owned by a script, reusable, and the pool's capacity and use (logged by the script).
// 1.1.0: the door's hash for a door handle, for TASK::_BREACH_DOOR (open_access.luau v12.2). Why (1.0.2.1 code,
// 2026-12-21): _BREACH_DOOR (0x044bcc50 -> 0x044f8090) takes (ped, u32 door hash, bool start) and finds the door
// through 0x02c12ff0 -> 0x0135f2e0, a chained hash map of { u32 hash, u64 door handle, next } with the bucket array
// at image +0x7c22890 and the bucket count (u32) at +0x7c22898 (bucket = hash % count). The map is filled from a
// data file (0x02721e80 -> 0x014a4a50 -> 0x014a4c30) and read by the game without a lock. No native gives the
// hash of a handle, so this plugin walks the map for it, read only:
//   "open_access:door_hash_request" { "handle": "0x<16 hex digits>" } -> "open_access:door_hash"
//   { "handle": "0x...", "hash": n } or { "handle": "0x...", "hash": null, "why": "..." }
// GPL-3.0-or-later.
#include <vise.hpp>

#define NOMINMAX
#include <windows.h>

#include <algorithm>
#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

namespace {

struct Code {
    std::uintptr_t rva;
    std::vector<std::uint8_t> bytes;
};

// 00686700 head: prologue, mov eax, [rip -> 07c22980] (the lock word).
const Code kLookupHead{0x00686700, {0x41, 0x57, 0x41, 0x56, 0x41, 0x54, 0x56, 0x57, 0x53, 0x48, 0x83, 0xec, 0x28, 0x8b,
                                    0x05, 0x6d, 0xc2, 0x59, 0x07, 0x48, 0x89, 0xce, 0x49, 0xbf, 0x00, 0x00, 0x00, 0x00,
                                    0xff, 0xff}};
// The read lock's fast path: lea ecx, [r14 + 1]; mov eax, r14d; lock cmpxchg [rip -> 07c22980], ecx; jne.
const Code kAcquire{0x0068679b, {0x41, 0x8d, 0x4e, 0x01, 0x44, 0x89, 0xf0, 0xf0, 0x0f, 0xb1, 0x0d, 0xd6, 0xc1, 0x59,
                                 0x07, 0x75, 0x8a}};
// The table reads: mov edx, [rip -> 07c22880] (group count) ... mov rax, [rip -> 07c22888] (groups).
const Code kTable{0x006867f6, {0x8b, 0x15, 0x84, 0xc0, 0x59, 0x07, 0x85, 0xd2, 0x0f, 0x84, 0x9c, 0x00, 0x00, 0x00, 0x41,
                               0x89, 0xf0, 0x48, 0x8b, 0x05, 0x7a, 0xc0, 0x59, 0x07, 0x89, 0xf1, 0xff, 0xca, 0x31, 0xff}};
// The record pool's fullness check in its allocator 0135ee40: mov rcx, [rip -> 07c22df0]; mov edx, [rcx+0xc]
// (capacity); cmp edx, [rcx+0x10] (used).
const Code kPoolCheck{0x0135ef45, {0x48, 0x8b, 0x0d, 0xa4, 0x3e, 0x8c, 0x06, 0x8b, 0x51, 0x0c, 0x3b, 0x51, 0x10}};
// The allocator reuses only a record whose byte +0x22 is 0: cmp byte [r9+rbx+0x22], 0.
const Code kReusable{0x0135efae, {0x41, 0x80, 0x7c, 0x19, 0x22, 0x00}};
// 017ca6d0 (a script's request resource on a door): the map's value is the record; bit 0x2 of +0x22 = owned.
const Code kOwnedBit{0x017ca6d0, {0x53, 0x48, 0x83, 0xec, 0x20, 0x89, 0xd3, 0xe8, 0x24, 0xc0, 0xeb, 0xfe, 0x48, 0x85,
                                  0xc0, 0x74, 0x0d, 0x8a, 0x48, 0x22, 0x00, 0xdb, 0x80, 0xe1, 0xfd, 0x08, 0xd9, 0x88,
                                  0x48, 0x22, 0x48, 0x83, 0xc4, 0x20, 0x5b, 0xc3}};
// 00fe5c30 (the door object is linked to its record): mov [rsi+0x2c], ecx; or byte [rsi+0x22], 1.
const Code kLinkedBit{0x00fe5c6f, {0x89, 0x4e, 0x2c, 0x80, 0x4e, 0x22, 0x01}};
// The release: lea rcx, [rip -> 07c22980]; call 00323580.
const Code kReleaseCall{0x006868a2, {0x48, 0x8d, 0x0d, 0xd7, 0xc0, 0x59, 0x07, 0xe8, 0xd2, 0xcc, 0xc9, 0xff}};
// 00323580: prologue, mov edi, -1; lock xadd [rcx], edi; dec edi; test dil, dil.
const Code kRelease{0x00323580, {0x41, 0x57, 0x41, 0x56, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xec, 0x28, 0xbf, 0xff,
                                 0xff, 0xff, 0xff, 0xf0, 0x0f, 0xc1, 0x39, 0xff, 0xcf, 0x40, 0x84, 0xff}};

// 0135f2e0 (door hash -> door handle): mov r9d, [rip -> 07c22898] (bucket count) ... mov r10, [rip -> 07c22890]
// (buckets); div; walk { +0 u32 hash, +8 u64 handle, +0x10 next }.
const Code kHashLookup{0x0135f2e0, {0x44, 0x8b, 0x0d, 0xb1, 0x35, 0x8c, 0x06, 0x45, 0x85, 0xc9, 0x74, 0x2e, 0x41, 0x89,
                                    0xd0, 0x89, 0xd0, 0x31, 0xd2, 0x4c, 0x8b, 0x15, 0x96, 0x35, 0x8c, 0x06, 0x41, 0xf7,
                                    0xf1, 0x49, 0x8b, 0x14, 0xd2, 0x31, 0xc0, 0x48, 0x85, 0xd2, 0x74, 0x1a, 0x31, 0xc0,
                                    0x44, 0x39, 0x02, 0x74, 0x0f, 0x48, 0x8b, 0x52, 0x10, 0x48, 0x85, 0xd2, 0x75, 0xf2,
                                    0xeb, 0x08, 0x31, 0xc0, 0xeb, 0x04, 0x48, 0x8b, 0x42, 0x08, 0x48, 0x89, 0x01, 0xc3}};
constexpr std::uintptr_t kHashBuckets = 0x07c22890, kHashCount = 0x07c22898;
constexpr std::uint32_t kMaxHashBuckets = 1u << 22;
constexpr std::size_t kMaxHashNodes = 1u << 22;  // a chain longer than this in all is not a map this plugin knows

constexpr std::uintptr_t kLock = 0x07c22980, kGroupCount = 0x07c22880, kGroups = 0x07c22888, kPool = 0x07c22df0;
constexpr std::size_t kRecordFlags = 0x22;  // the record's byte the allocator tests (kReusable)
constexpr std::uint8_t kLinked = 0x1, kOwned = 0x2;
constexpr std::uint32_t kWriterBits = 0x1ff0000u;
constexpr std::size_t kGroupBytes = 0x110, kSlots = 16, kEntries = 0x10, kEntryBytes = 16;
constexpr std::size_t kMaxDoors = 1u << 17;        // copy buffer; more is reported as truncated
constexpr std::size_t kHandlesPerPart = 1000;      // 1000 * 16 hex digits = 16000 bytes, one Luau string
static_assert(kHandlesPerPart * 16 <= 16u * 1024u, "a part's handle string must fit the Luau 16 KiB string limit");
static_assert(kHandlesPerPart * 16 + 320 + 2 <= VISE_EVENT_MAX_PAYLOAD_BYTES, "a part must fit one event payload");
// The group count is a power of two (00686700 masks the probe with count - 1). A count that is not, or is past
// this, is not a door map this plugin understands: it answers an error instead of walking it under the lock.
constexpr std::uint32_t kMaxGroups = 1u << 20;

constexpr std::string_view kRequest = "open_access:doors_request";
constexpr std::string_view kReply = "open_access:doors";
constexpr std::string_view kHashRequest = "open_access:door_hash_request";
constexpr std::string_view kHashReply = "open_access:door_hash";

vise::Host g_host{nullptr};
vise_handle_t g_sub{};
vise_handle_t g_hash_sub{};
bool g_hash_ok = false;
std::uint8_t* g_base = nullptr;
bool g_ok = false;
std::uint32_t g_seq = 0;
std::vector<std::uint64_t> g_buf;

using ReleaseFn = void (*)(volatile LONG* lock);

void Log(vise_log_level_t level, const char* fmt, ...) {
    char b[512];
    va_list ap;
    va_start(ap, fmt);
    std::vsnprintf(b, sizeof b, fmt, ap);
    va_end(ap);
    g_host.log(level, std::string("open_access_doors: ") + b);
}

struct Walk {
    std::uint32_t groups = 0;
    std::size_t count = 0;  // doors listed: the ones whose record has kLinked
    std::size_t registered = 0, owned = 0, reusable = 0;
    std::uint32_t capacity = 0, used = 0;
    bool busy = false, fault = false, truncated = false, bad_count = false;
};

// The copy under the read lock. No C++ objects here (SEH frame); the lock is released on every path.
void CopyLocked(std::uint64_t* out, std::size_t cap, Walk* w) {
    volatile LONG* lock = reinterpret_cast<volatile LONG*>(g_base + kLock);
    const auto release = reinterpret_cast<ReleaseFn>(g_base + kRelease.rva);
    bool held = false;
    for (int tries = 0; tries < 8 && !held; ++tries) {
        const LONG v = *lock;
        if (static_cast<std::uint32_t>(v) & kWriterBits) break;  // a writer holds or waits: do not wait, answer busy
        held = InterlockedCompareExchange(lock, v + 1, v) == v;
    }
    if (!held) {
        w->busy = true;
        return;
    }
    __try {
        const std::uint32_t n = *reinterpret_cast<volatile std::uint32_t*>(g_base + kGroupCount);
        const std::uint8_t* groups = *reinterpret_cast<std::uint8_t* const volatile*>(g_base + kGroups);
        w->groups = n;
        if (n > kMaxGroups || (n & (n - 1)) != 0) {
            w->bad_count = true;
        } else if (groups) {
            for (std::uint32_t g = 0; g < n; ++g) {
                const std::uint8_t* grp = groups + static_cast<std::size_t>(g) * kGroupBytes;
                for (std::size_t i = 0; i < kSlots; ++i) {
                    if (grp[i] >= 0x80) continue;  // empty or deleted
                    const std::uint8_t* e = grp + kEntries + i * kEntryBytes;
                    const std::uint64_t key = *reinterpret_cast<const std::uint64_t*>(e);
                    const std::uint64_t obj = *reinterpret_cast<const std::uint64_t*>(e + 8);
                    if (!key || !obj) continue;
                    ++w->registered;
                    const std::uint8_t flags = reinterpret_cast<const volatile std::uint8_t*>(obj)[kRecordFlags];
                    if (flags & kOwned) ++w->owned;
                    if (flags == 0) ++w->reusable;
                    if (!(flags & kLinked)) continue;  // not loaded near the player: no request for it
                    if (w->count < cap)
                        out[w->count++] = key;
                    else
                        w->truncated = true;
                }
            }
        }
        if (const std::uint8_t* pool = *reinterpret_cast<std::uint8_t* const volatile*>(g_base + kPool)) {
            w->capacity = *reinterpret_cast<const volatile std::uint32_t*>(pool + 0xc);
            w->used = *reinterpret_cast<const volatile std::uint32_t*>(pool + 0x10);
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        w->fault = true;
    }
    release(lock);
}

std::uint32_t g_refused = 0;
void Reply(const std::string& json) {
    const vise_status_t st = g_host.emit_event(kReply, json, VISE_EVENT_EMIT_DEFERRED | VISE_EVENT_EMIT_EXCLUDE_SELF);
    if (st != VISE_OK && g_refused++ < 5)
        Log(VISE_LOG_WARN, "the host refused a %s part of %zu bytes (%s); that list is incomplete", kReply.data(),
            json.size(), vise_status_name(st));
}

void VISE_CALL OnRequest(void*, vise_str_view_t, vise_str_view_t) {
    try {
        const std::uint32_t seq = ++g_seq;
        char head[320];
        if (!g_ok) {
            std::snprintf(head, sizeof head, "{\"seq\":%u,\"error\":\"the door map code differs from build 1.0.2.1\"}", seq);
            Reply(head);
            return;
        }
        Walk w;
        CopyLocked(g_buf.data(), g_buf.size(), &w);
        if (w.busy) {
            std::snprintf(head, sizeof head, "{\"seq\":%u,\"busy\":true}", seq);
            Reply(head);
            return;
        }
        if (w.bad_count) {
            std::snprintf(head, sizeof head, "{\"seq\":%u,\"error\":\"the door map has %u groups, not a power of two up to %u\"}",
                          seq, w.groups, kMaxGroups);
            Reply(head);
            return;
        }
        if (w.fault) {
            std::snprintf(head, sizeof head, "{\"seq\":%u,\"error\":\"reading the door map faulted\"}", seq);
            Reply(head);
            Log(VISE_LOG_WARN, "reading the door map faulted (groups %u, %zu doors read)", w.groups, w.count);
            return;
        }
        if (w.truncated) Log(VISE_LOG_WARN, "more than %zu registered doors; the rest are left out", g_buf.size());
        const std::size_t parts = w.count ? (w.count + kHandlesPerPart - 1) / kHandlesPerPart : 1;
        std::string json;
        json.reserve(kHandlesPerPart * 16 + 324);
        for (std::size_t p = 0; p < parts; ++p) {
            std::snprintf(head, sizeof head,
                          "{\"seq\":%u,\"part\":%zu,\"parts\":%zu,\"total\":%zu,\"groups\":%u,\"truncated\":%s,"
                          "\"registered\":%zu,\"owned\":%zu,\"reusable\":%zu,\"capacity\":%u,\"used\":%u,"
                          "\"handles\":\"",
                          seq, p + 1, parts, w.count, w.groups, w.truncated ? "true" : "false", w.registered, w.owned,
                          w.reusable, w.capacity, w.used);
            json = head;
            const std::size_t end = std::min(w.count, (p + 1) * kHandlesPerPart);
            for (std::size_t i = p * kHandlesPerPart; i < end; ++i) {
                char h[24];
                std::snprintf(h, sizeof h, "%016llX", static_cast<unsigned long long>(g_buf[i]));
                json += h;
            }
            json += "\"}";
            Reply(json);
        }
    } catch (...) {
    }
}

// The hash whose node holds `handle`. 0 = found (out set), 1 = none, 2 = the map is not one this plugin knows,
// 3 = reading faulted. No C++ objects here (SEH frame).
int FindHash(std::uint64_t handle, std::uint32_t* out) {
    __try {
        const std::uint32_t n = *reinterpret_cast<volatile std::uint32_t*>(g_base + kHashCount);
        const std::uint8_t* const* buckets = *reinterpret_cast<const std::uint8_t* const* const volatile*>(g_base + kHashBuckets);
        if (n == 0 || !buckets) return 1;
        if (n > kMaxHashBuckets) return 2;
        std::size_t steps = 0;
        for (std::uint32_t b = 0; b < n; ++b) {
            for (const std::uint8_t* node = buckets[b]; node; node = *reinterpret_cast<const std::uint8_t* const*>(node + 0x10)) {
                if (++steps > kMaxHashNodes) return 2;
                if (*reinterpret_cast<const std::uint64_t*>(node + 8) == handle) {
                    *out = *reinterpret_cast<const std::uint32_t*>(node);
                    return 0;
                }
            }
        }
        return 1;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 3;
    }
}

void VISE_CALL OnHashRequest(void*, vise_str_view_t, vise_str_view_t payload) {
    try {
        const std::string_view p = vise::view(payload);
        const std::size_t at = p.find("0x");
        std::uint64_t handle = 0;
        std::size_t digits = 0;
        if (at != std::string_view::npos) {
            for (std::size_t i = at + 2; i < p.size() && digits < 16; ++i, ++digits) {
                const char c = p[i];
                int v = -1;
                if (c >= '0' && c <= '9') v = c - '0';
                else if (c >= 'a' && c <= 'f') v = c - 'a' + 10;
                else if (c >= 'A' && c <= 'F') v = c - 'A' + 10;
                if (v < 0) break;
                handle = (handle << 4) | static_cast<std::uint64_t>(v);
            }
        }
        char out[200];
        if (digits == 0 || handle == 0) {
            std::snprintf(out, sizeof out, "{\"handle\":null,\"hash\":null,\"why\":\"no door handle in the request\"}");
        } else if (!g_hash_ok) {
            std::snprintf(out, sizeof out, "{\"handle\":\"0x%016llX\",\"hash\":null,\"why\":\"the door hash code differs from build 1.0.2.1\"}",
                          static_cast<unsigned long long>(handle));
        } else {
            std::uint32_t hash = 0;
            const int r = FindHash(handle, &hash);
            if (r == 0)
                std::snprintf(out, sizeof out, "{\"handle\":\"0x%016llX\",\"hash\":%u}", static_cast<unsigned long long>(handle), hash);
            else
                std::snprintf(out, sizeof out, "{\"handle\":\"0x%016llX\",\"hash\":null,\"why\":\"%s\"}",
                              static_cast<unsigned long long>(handle),
                              r == 1 ? "the game has no hash for this door" : r == 2 ? "the door hash map is not one this plugin knows" : "reading the door hash map faulted");
        }
        const vise_status_t st = g_host.emit_event(kHashReply, out, VISE_EVENT_EMIT_DEFERRED | VISE_EVENT_EMIT_EXCLUDE_SELF);
        if (st != VISE_OK && g_refused++ < 5)
            Log(VISE_LOG_WARN, "the host refused a %s reply (%s)", kHashReply.data(), vise_status_name(st));
    } catch (...) {
    }
}

bool Matches(const Code& c) { return std::memcmp(g_base + c.rva, c.bytes.data(), c.bytes.size()) == 0; }

}  // namespace

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info) {
    try {
        const vise::Host api(host);
        if (const auto s = api.check(); s != VISE_OK) return s;
        if (g_host) return VISE_ERR_ALREADY_REGISTERED;
        if (const auto s = vise::fill_info(info, "open_access_doors", "1.1.0", "trustxix"); s != VISE_OK) return s;
        g_host = api;
        if (!api.has_events()) {
            Log(VISE_LOG_WARN, "the host has no event bus; doing nothing");
            return VISE_OK;
        }
        vise_target_image_info_v1 img{};
        img.size = sizeof img;
        if (api.target_image(&img) != VISE_OK || !img.base_address || img.image_size < kLock + 8 ||
            vise::view(img.build) != "1.0.2.1") {
            Log(VISE_LOG_WARN, "no matched 1.0.2.1 game image; the door list stays off");
        } else {
            g_base = reinterpret_cast<std::uint8_t*>(static_cast<std::uintptr_t>(img.base_address));
            g_ok = Matches(kLookupHead) && Matches(kAcquire) && Matches(kTable) && Matches(kReleaseCall) &&
                   Matches(kRelease) && Matches(kPoolCheck) && Matches(kReusable) && Matches(kOwnedBit) &&
                   Matches(kLinkedBit);
            if (!g_ok) Log(VISE_LOG_WARN, "the door map code differs from build 1.0.2.1; the door list stays off");
            g_hash_ok = Matches(kHashLookup);
            if (!g_hash_ok) Log(VISE_LOG_WARN, "the door hash code differs from build 1.0.2.1; door hashes stay off");
        }
        g_buf.resize(kMaxDoors);
        if (const auto s = api.subscribe_event(kRequest, &OnRequest, nullptr, &g_sub); s != VISE_OK) {
            Log(VISE_LOG_WARN, "subscribing to %s failed (%s)", kRequest.data(), vise_status_name(s));
            return VISE_OK;
        }
        if (const auto s = api.subscribe_event(kHashRequest, &OnHashRequest, nullptr, &g_hash_sub); s != VISE_OK)
            Log(VISE_LOG_WARN, "subscribing to %s failed (%s)", kHashRequest.data(), vise_status_name(s));
        Log(VISE_LOG_INFO, "ready (1.1.0): door map %s, door hashes %s; answers %s in %s and %s in %s", g_ok ? "checked" : "OFF",
            g_hash_ok ? "checked" : "OFF", kRequest.data(), kReply.data(), kHashRequest.data(), kHashReply.data());
        return VISE_OK;
    } catch (...) {
        return VISE_ERR_INTERNAL;
    }
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* host) {
    if (!g_host || g_host.get() != host) return;
    if (vise_handle_valid(g_sub)) (void)g_host.unsubscribe_event(g_sub);
    if (vise_handle_valid(g_hash_sub)) (void)g_host.unsubscribe_event(g_hash_sub);
    g_sub = {};
    g_hash_sub = {};
    g_host = vise::Host{nullptr};
}
