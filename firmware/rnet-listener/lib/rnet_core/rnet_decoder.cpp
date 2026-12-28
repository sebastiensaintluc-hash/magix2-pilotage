#include "rnet_decoder.h"

#include <stdio.h>
#include <string.h>

int8_t rnet_i8(uint8_t raw) { return (int8_t)raw; }

const char *rnet_kind_name(RnetKind kind) {
  switch (kind) {
    case RNET_KIND_JOYSTICK:
      return "joystick";
    case RNET_KIND_SPEED:
      return "vitesse";
    case RNET_KIND_BATTERY:
      return "batterie";
    case RNET_KIND_PROFILE:
      return "profil";
    case RNET_KIND_MODE:
      return "mode";
    case RNET_KIND_HORN:
      return "klaxon";
    case RNET_KIND_LIGHTS:
      return "feux";
    case RNET_KIND_HEARTBEAT:
      return "heartbeat";
    case RNET_KIND_SLEEP:
      return "veille";
    case RNET_KIND_AUTH:
      return "auth";
    case RNET_KIND_PARAM:
      return "parametre";
    case RNET_KIND_MOTOR:
      return "moteur";
    case RNET_KIND_POWER:
      return "alimentation";
    case RNET_KIND_UNKNOWN:
    default:
      return "inconnu";
  }
}

static void set_unknown(const CanFrame *frame, RnetDecoded *out) {
  out->kind = RNET_KIND_UNKNOWN;
  out->known = false;
  if (frame->extended) {
    snprintf(out->label, sizeof(out->label), "Etendu 0x%08lX", (unsigned long)frame->id);
  } else {
    snprintf(out->label, sizeof(out->label), "Standard 0x%03lX", (unsigned long)frame->id);
  }
  snprintf(out->detail, sizeof(out->detail), "DLC=%u", (unsigned)frame->dlc);
}

static int profile_from_code(uint8_t code) {
  if (code >= 0x40 && code <= 0x48) {
    return (int)(code - 0x40);
  }
  if (code <= 8) {
    return (int)code;
  }
  return -1;
}

void rnet_decode(const CanFrame *frame, RnetDecoded *out) {
  memset(out, 0, sizeof(*out));
  out->profile = -1;
  out->mode = -1;
  out->joy_x = 0;
  out->joy_y = 0;

  if (frame == NULL) {
    CanFrame empty;
    memset(&empty, 0, sizeof(empty));
    set_unknown(&empty, out);
    return;
  }

  const uint32_t id = frame->id;
  const uint8_t dlc = frame->dlc > 8 ? 8 : frame->dlc;

  if (!frame->extended) {
    if (id == 0x000) {
      out->kind = RNET_KIND_SLEEP;
      out->known = true;
      snprintf(out->label, sizeof(out->label), "Veille");
      snprintf(out->detail, sizeof(out->detail), frame->rtr ? "demande sommeil" : "acquittement");
      return;
    }
    if (id == 0x00C) {
      out->kind = RNET_KIND_HEARTBEAT;
      out->known = true;
      snprintf(out->label, sizeof(out->label), "Test reseau");
      snprintf(out->detail, sizeof(out->detail), "JSM controle bus");
      return;
    }
    if (id == 0x00E) {
      out->kind = RNET_KIND_HEARTBEAT;
      out->known = true;
      snprintf(out->label, sizeof(out->label), "Heartbeat serie");
      if (dlc >= 4) {
        snprintf(out->detail, sizeof(out->detail), "serie %02X%02X%02X%02X", frame->data[0],
                 frame->data[1], frame->data[2], frame->data[3]);
      }
      return;
    }
    if (id == 0x050) {
      out->kind = RNET_KIND_PROFILE;
      out->known = true;
      snprintf(out->label, sizeof(out->label), "Info profil");
      if (dlc >= 4) {
        // Formats observes : 050#c000ff00 / d000ff02 / f000ff01 et 050#Ss0M00XX
        int p = -1;
        if (frame->data[2] == 0xFF) {
          p = (int)frame->data[3];
        } else if (dlc >= 3) {
          p = profile_from_code(frame->data[2]);
        }
        if (p >= 0 && p <= 8) {
          out->profile = p;
          snprintf(out->detail, sizeof(out->detail), "profil %d", p);
        } else {
          snprintf(out->detail, sizeof(out->detail), "%02X %02X %02X %02X", frame->data[0],
                   frame->data[1], frame->data[2], frame->data[3]);
        }
      }
      return;
    }
    if (id == 0x051) {
      out->kind = RNET_KIND_PROFILE;
      out->known = true;
      snprintf(out->label, sizeof(out->label), "Select profil");
      if (dlc >= 3) {
        int p = profile_from_code(frame->data[2]);
        out->profile = p;
        snprintf(out->detail, sizeof(out->detail), "profil %d", p);
      }
      return;
    }
    if (id == 0x060) {
      out->kind = RNET_KIND_MODE;
      out->known = true;
      snprintf(out->label, sizeof(out->label), "Attribut mode");
      if (dlc >= 2) {
        snprintf(out->detail, sizeof(out->detail), "%02X %02X", frame->data[0], frame->data[1]);
      }
      return;
    }
    if (id == 0x061) {
      out->kind = RNET_KIND_MODE;
      out->known = true;
      if (dlc >= 2 && frame->data[0] == 0x40 && frame->data[1] >= 0x40) {
        out->mode = (int)(frame->data[1] - 0x40);
        snprintf(out->label, sizeof(out->label), "Suspendre mode");
        snprintf(out->detail, sizeof(out->detail), "mode %d", out->mode);
      } else if (dlc >= 2 && frame->data[0] == 0x00 && frame->data[1] >= 0x40) {
        out->mode = (int)(frame->data[1] - 0x40);
        snprintf(out->label, sizeof(out->label), "Select mode");
        snprintf(out->detail, sizeof(out->detail), "mode %d", out->mode);
      } else {
        snprintf(out->label, sizeof(out->label), "Controle mode");
        snprintf(out->detail, sizeof(out->detail), "DLC=%u", (unsigned)dlc);
      }
      return;
    }
    if (id >= 0x780 && id <= 0x78F) {
      out->kind = RNET_KIND_PARAM;
      out->known = true;
      out->slot = (uint8_t)(id - 0x780);
      snprintf(out->label, sizeof(out->label), "Param demande");
      snprintf(out->detail, sizeof(out->detail), "slot %u", (unsigned)out->slot);
      return;
    }
    if (id >= 0x790 && id <= 0x79F) {
      out->kind = RNET_KIND_PARAM;
      out->known = true;
      out->slot = (uint8_t)(id - 0x790);
      snprintf(out->label, sizeof(out->label), "Param reponse");
      snprintf(out->detail, sizeof(out->detail), "slot %u", (unsigned)out->slot);
      return;
    }
    set_unknown(frame, out);
    return;
  }

  // Trames etendues 29 bits (conventions open-rnet / can2RNET)
  if ((id & 0xFFFFF0FFu) == 0x02000000u) {
    out->kind = RNET_KIND_JOYSTICK;
    out->known = true;
    out->slot = (uint8_t)((id >> 8) & 0xF);
    snprintf(out->label, sizeof(out->label), "Joystick CJSM2");
    if (dlc >= 2) {
      out->joy_x = rnet_i8(frame->data[0]);
      out->joy_y = rnet_i8(frame->data[1]);
      snprintf(out->detail, sizeof(out->detail), "X=%d Y=%d slot %u", (int)out->joy_x,
               (int)out->joy_y, (unsigned)out->slot);
    }
    return;
  }
  if ((id & 0xFFFFF0FFu) == 0x0A040000u) {
    out->kind = RNET_KIND_SPEED;
    out->known = true;
    out->slot = (uint8_t)((id >> 8) & 0xF);
    snprintf(out->label, sizeof(out->label), "Niveau vitesse");
    if (dlc >= 1) {
      out->speed_pct = frame->data[0];
      snprintf(out->detail, sizeof(out->detail), "%u %% slot %u", (unsigned)out->speed_pct,
               (unsigned)out->slot);
    }
    return;
  }
  if ((id & 0xFFFFF0F0u) == 0x0C040000u) {
    out->kind = RNET_KIND_HORN;
    out->known = true;
    out->slot = (uint8_t)((id >> 8) & 0xF);
    out->horn_on = ((id & 0x0F) == 0);
    snprintf(out->label, sizeof(out->label), out->horn_on ? "Klaxon ON" : "Klaxon OFF");
    snprintf(out->detail, sizeof(out->detail), "slot %u", (unsigned)out->slot);
    return;
  }
  if ((id & 0xFFFF0000u) == 0x0C000000u) {
    out->kind = RNET_KIND_LIGHTS;
    out->known = true;
    snprintf(out->label, sizeof(out->label), "Feux / clignotants");
    if (dlc >= 1) {
      snprintf(out->detail, sizeof(out->detail), "masque %02X", frame->data[0]);
    }
    return;
  }
  if ((id & 0xFFFFF0FFu) == 0x1C0C0000u) {
    out->kind = RNET_KIND_BATTERY;
    out->known = true;
    out->slot = (uint8_t)((id >> 8) & 0xF);
    snprintf(out->label, sizeof(out->label), "Batterie");
    if (dlc >= 1) {
      out->battery_pct = frame->data[0];
      snprintf(out->detail, sizeof(out->detail), "%u %% slot %u", (unsigned)out->battery_pct,
               (unsigned)out->slot);
    }
    return;
  }
  if ((id & 0xFFFFF0FFu) == 0x14300000u) {
    out->kind = RNET_KIND_MOTOR;
    out->known = true;
    out->slot = (uint8_t)((id >> 8) & 0xF);
    snprintf(out->label, sizeof(out->label), "Courant moteurs");
    if (dlc >= 4) {
      uint16_t left = (uint16_t)frame->data[0] | ((uint16_t)frame->data[1] << 8);
      uint16_t right = (uint16_t)frame->data[2] | ((uint16_t)frame->data[3] << 8);
      snprintf(out->detail, sizeof(out->detail), "G=%u D=%u", (unsigned)left, (unsigned)right);
    }
    return;
  }
  if (id == 0x03C30F0Fu) {
    out->kind = RNET_KIND_HEARTBEAT;
    out->known = true;
    snprintf(out->label, sizeof(out->label), "Heartbeat JSM");
    snprintf(out->detail, sizeof(out->detail), "periodique");
    return;
  }
  if ((id >> 24) == 0x1F) {
    out->kind = RNET_KIND_AUTH;
    out->known = true;
    snprintf(out->label, sizeof(out->label), "Auth serie");
    snprintf(out->detail, sizeof(out->detail), frame->rtr ? "challenge RTR" : "reponse");
    return;
  }
  if ((id & 0xFFFFF0F0u) == 0x1C240000u) {
    out->kind = RNET_KIND_POWER;
    out->known = true;
    out->slot = (uint8_t)((id >> 8) & 0xF);
    snprintf(out->label, sizeof(out->label), ((id & 0x0F) == 0x01) ? "Module pret" : "Extinction");
    snprintf(out->detail, sizeof(out->detail), "slot %u", (unsigned)out->slot);
    return;
  }
  if (id == 0x00E00000u) {
    out->kind = RNET_KIND_HEARTBEAT;
    out->known = true;
    snprintf(out->label, sizeof(out->label), "Heartbeat serie XTD");
    return;
  }

  set_unknown(frame, out);
}
