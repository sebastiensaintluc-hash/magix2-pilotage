#include "csv_format.h"

#include <stdio.h>
#include <string.h>

const char *csv_header(void) {
  return "t_ms,id_hex,ext,rtr,dlc,data_hex,kind,detail\n";
}

size_t csv_format_id(const CanFrame *frame, char *out, size_t out_len) {
  if (!frame || !out || out_len < 4) {
    return 0;
  }
  int n;
  if (frame->extended) {
    n = snprintf(out, out_len, "%08lX", (unsigned long)frame->id);
  } else {
    n = snprintf(out, out_len, "%03lX", (unsigned long)frame->id);
  }
  return n > 0 ? (size_t)n : 0;
}

size_t csv_format_payload(const CanFrame *frame, char *out, size_t out_len) {
  if (!frame || !out || out_len == 0) {
    return 0;
  }
  out[0] = '\0';
  size_t used = 0;
  uint8_t dlc = frame->dlc > 8 ? 8 : frame->dlc;
  if (frame->rtr) {
    if (out_len < 2) {
      return 0;
    }
    out[0] = 'R';
    out[1] = '\0';
    return 1;
  }
  for (uint8_t i = 0; i < dlc; i++) {
    if (used + 2 >= out_len) {
      break;
    }
    int n = snprintf(out + used, out_len - used, "%02X", frame->data[i]);
    if (n < 0) {
      return 0;
    }
    used += (size_t)n;
  }
  return used;
}

static void csv_escape_copy(char *dst, size_t dst_len, const char *src) {
  if (!dst || dst_len == 0) {
    return;
  }
  size_t j = 0;
  bool need_quote = false;
  for (const char *p = src; p && *p; p++) {
    if (*p == ',' || *p == '"' || *p == '\n') {
      need_quote = true;
      break;
    }
  }
  if (!need_quote) {
    snprintf(dst, dst_len, "%s", src ? src : "");
    return;
  }
  if (j + 1 < dst_len) {
    dst[j++] = '"';
  }
  for (const char *p = src; p && *p && j + 2 < dst_len; p++) {
    if (*p == '"') {
      if (j + 3 >= dst_len) {
        break;
      }
      dst[j++] = '"';
    }
    dst[j++] = *p;
  }
  if (j + 1 < dst_len) {
    dst[j++] = '"';
  }
  dst[j] = '\0';
}

size_t csv_format_frame(const CanFrame *frame, const RnetDecoded *decoded, char *out,
                        size_t out_len) {
  if (!frame || !out || out_len < 16) {
    return 0;
  }
  char id[12];
  char payload[20];
  char detail_esc[96];
  csv_format_id(frame, id, sizeof(id));
  csv_format_payload(frame, payload, sizeof(payload));
  const char *kind = decoded ? rnet_kind_name(decoded->kind) : "inconnu";
  const char *detail = decoded ? decoded->detail : "";
  csv_escape_copy(detail_esc, sizeof(detail_esc), detail);

  int n = snprintf(out, out_len, "%lu,%s,%d,%d,%u,%s,%s,%s\n", (unsigned long)frame->t_ms, id,
                   frame->extended ? 1 : 0, frame->rtr ? 1 : 0, (unsigned)frame->dlc, payload, kind,
                   detail_esc);
  if (n < 0 || (size_t)n >= out_len) {
    return 0;
  }
  return (size_t)n;
}
