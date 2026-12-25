/* -----------------------------------------------------------------------------
 * File   : html_model_dpi.c
 * Owner  : Eslam Ashraf
 * Brief  : Connects the simulator to the HTML core explorer
 * -----------------------------------------------------------------------------
 * The simulator starts Node.js, and Node.js runs the model out of the page
 * (html_model.js). The two talk over the input and the output of that program:
 *
 *   simulator  -- line of text ----->  Node.js      load a program, end, messages
 *              <- lines of text -----
 *              -- 'S' + 8 numbers -->               one clock cycle
 *              <- all signals -------
 *
 * A clock cycle has two steps, "send" and "get". Between them the model works on its own
 * processor core, and the simulator can already go on.
 *
 * There is no server to start and no port to choose. If the simulator stops for any
 * reason, the model sees the end of its input and stops too.
 * ----------------------------------------------------------------------------- */

#include <windows.h>
#include <stdio.h>
#include <string.h>

#define LINE_BYTES     4096
#define REQUEST_WORDS  8
#define STATUS_WORDS   4

static HANDLE to_model    = NULL;
static HANDLE from_model  = NULL;
static HANDLE model       = NULL;
static char   line[LINE_BYTES];

/* Sends or receives exactly this many bytes. 0 = the model has stopped. */
static int transfer(HANDLE pipe, void *data, DWORD bytes, int write) {
  char *next = data;
  DWORD done;

  while (bytes > 0) {
    int ok = write ? WriteFile(pipe, next, bytes, &done, NULL) : ReadFile(pipe, next, bytes, &done, NULL);
    if (!ok || done == 0) return 0;
    next  += done;
    bytes -= done;
  }
  return 1;
}

/* Starts the program in "command". 1 = it runs. */
int html_model_start(const char *command) {
  SECURITY_ATTRIBUTES inherit = {sizeof inherit, NULL, TRUE};
  STARTUPINFOA        start;
  PROCESS_INFORMATION started;
  HANDLE              model_in, model_out;

  if (!CreatePipe(&model_in, &to_model, &inherit, 1 << 16))    return 0;
  if (!CreatePipe(&from_model, &model_out, &inherit, 1 << 16)) return 0;
  SetHandleInformation(to_model,   HANDLE_FLAG_INHERIT, 0);
  SetHandleInformation(from_model, HANDLE_FLAG_INHERIT, 0);

  memset(&start, 0, sizeof start);
  start.cb         = sizeof start;
  start.dwFlags    = STARTF_USESTDHANDLES;
  start.hStdInput  = model_in;
  start.hStdOutput = model_out;
  start.hStdError  = GetStdHandle(STD_ERROR_HANDLE);

  strncpy(line, command, LINE_BYTES - 1);
  if (!CreateProcessA(NULL, line, NULL, NULL, TRUE, CREATE_NO_WINDOW, NULL, NULL, &start, &started)) return 0;

  CloseHandle(model_in);
  CloseHandle(model_out);
  CloseHandle(started.hThread);
  model = started.hProcess;
  return 1;
}

/* Sends one line of text. */
int html_model_send(const char *text) {
  return transfer(to_model, (void *)text, strlen(text), 1) && transfer(to_model, "\n", 1, 1);
}

/* Waits for the next line of the answer. An empty line = the model has stopped. */
const char *html_model_line(void) {
  int length = 0;

  while (length < LINE_BYTES - 1) {
    if (!transfer(from_model, &line[length], 1, 0) || line[length] == '\n') break;
    length++;
  }
  line[length] = 0;
  return line;
}

/* Sends one clock cycle: what happens outside the core. */
int html_model_send_cycle(const unsigned int *request) {
  char message[1 + REQUEST_WORDS * sizeof *request];

  message[0] = 'S';
  memcpy(message + 1, request, sizeof message - 1);
  return transfer(to_model, message, sizeof message, 1);
}

/* Gets the answer to the oldest cycle: all signals of the core. */
int html_model_get_cycle(unsigned long long *value, unsigned long long *care, unsigned int *status, int signals) {
  return transfer(from_model, value,  signals * sizeof *value, 0) &&
         transfer(from_model, care,   signals * sizeof *care, 0) &&
         transfer(from_model, status, STATUS_WORDS * sizeof *status, 0);
}

/* 1 = there is something to read, so the next "get" will not wait. */
int html_model_ready(void) {
  DWORD bytes = 0;
  return !PeekNamedPipe(from_model, NULL, 0, NULL, &bytes, NULL) || bytes > 0;
}

/* Closes the connection and waits until the model has stopped. */
void html_model_stop(void) {
  if (model == NULL) return;
  CloseHandle(to_model);
  WaitForSingleObject(model, 5000);
  CloseHandle(from_model);
  CloseHandle(model);
  model = NULL;
}
