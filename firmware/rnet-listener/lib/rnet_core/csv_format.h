#pragma once

#include "rnet_decoder.h"
#include "rnet_frame.h"

#ifdef __cplusplus
extern "C" {
#endif

// En-tete CSV (sans BOM). Colonnes stables pour tableur / pandas.
const char *csv_header(void);

// Formate une ligne CSV terminee par '\n'. Retourne le nombre de caracteres
// ecrits (hors NUL), ou 0 si le tampon est trop petit.
size_t csv_format_frame(const CanFrame *frame, const RnetDecoded *decoded, char *out,
                        size_t out_len);

// Identifiant SocketCAN : 3 hex si standard, 8 hex si etendu.
size_t csv_format_id(const CanFrame *frame, char *out, size_t out_len);

// Payload hex compacte, ex. "0064".
size_t csv_format_payload(const CanFrame *frame, char *out, size_t out_len);

#ifdef __cplusplus
}
#endif
