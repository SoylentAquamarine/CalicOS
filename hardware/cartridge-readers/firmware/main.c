// CalicOS cartridge reader: the Raspberry Pi Pico side. EXPERIMENTAL.
// Reads the cartridge once at power-up, then acts as a read-only USB stick holding the result.
#include "pico/stdlib.h"
#include "hardware/adc.h"
#include "tusb.h"
#include "disk.h"

enum { D0 = 2, SER = 10, SCK = 11, LATCH = 12, ADDR_OFF = 13, DATA_OFF = 14, DATA_IN = 15, BUTTON = 16, LED = 17, ID0 = 18, ID1 = 19, SENSE0 = 20, CART_OK = 26 };
#define DATA_MASK (0xFFu << D0)
#define PAUSE() busy_wait_at_least_cycles(8)      // about 60 ns

// ------------------------------------------------------------ hal.h
void hal_lines(uint32_t v) {                      // top bit first; it ends up furthest down the chain
  for (int i = 23; i >= 0; i--) { gpio_put(SER, v >> i & 1); PAUSE(); gpio_put(SCK, 1); PAUSE(); gpio_put(SCK, 0); }
  PAUSE(); gpio_put(LATCH, 1); PAUSE(); gpio_put(LATCH, 0);
}
uint8_t hal_data(void) { return gpio_get_all() >> D0; }
void hal_drive(int v) {
  gpio_put(DATA_OFF, 1); PAUSE();                 // the two sides never drive each other: chip off, turn round, chip on
  if (v < 0) { gpio_set_dir_in_masked(DATA_MASK); gpio_put(DATA_IN, 1); }
  else { gpio_put(DATA_IN, 0); gpio_put_masked(DATA_MASK, (uint32_t)v << D0); gpio_set_dir_out_masked(DATA_MASK); }
  PAUSE(); gpio_put(DATA_OFF, 0); PAUSE();
}
bool hal_sense(int n) { sleep_us(20); return gpio_get(SENSE0 + n); }
void hal_wait_ns(uint32_t ns) { if (ns >= 100000) sleep_us(ns / 1000); else busy_wait_at_least_cycles(ns / 8 + 1); }

// ------------------------------------------------------------------
static int board, force; static cart_result result; static bool fault;
static void out(uint pin, bool v) { gpio_init(pin); gpio_put(pin, v); gpio_set_dir(pin, GPIO_OUT); }
static void lines_off(void) { gpio_put(ADDR_OFF, 1); gpio_put(DATA_OFF, 1); }
static uint32_t cart_mv(void) {                   // the cartridge's 5 V, through two equal resistors
  uint32_t s = 0; for (int i = 0; i < 16; i++) s += adc_read(); return s * 2 * 3300 / (16 * 4096);
}
static void read_it(void) {
  static const uint32_t idle[] = {0, 0xFF0000, 0xFFC000, 0xFF0000};
  fault = cart_mv() < 4300;
  if (!fault) {
    hal_lines(idle[board]); gpio_put(ADDR_OFF, 0); hal_drive(-1); sleep_ms(20);
    cart_read(board, force, &result);
    fault = cart_mv() < 4300;
    hal_lines(idle[board]); lines_off();
  }
  disk_make(board, &result, fault ? "The cartridge's 5 volts are too low, so it was not read. Unplug the USB cable now.\r\nCheck that the cartridge is the right way round, then look for a short circuit." : NULL);
}

int main(void) {
  out(ADDR_OFF, 1); out(DATA_OFF, 1); out(DATA_IN, 1); out(SER, 0); out(SCK, 0); out(LATCH, 0); out(LED, 0);
  gpio_init_mask(DATA_MASK); gpio_set_dir_in_masked(DATA_MASK);
  for (int i = 0; i < 8; i++) gpio_disable_pulls(D0 + i);
  gpio_init(BUTTON); gpio_pull_up(BUTTON); gpio_init(ID0); gpio_pull_up(ID0); gpio_init(ID1); gpio_pull_up(ID1);
  gpio_init(SENSE0); gpio_init(SENSE0 + 1); gpio_disable_pulls(SENSE0); gpio_disable_pulls(SENSE0 + 1);
  adc_init(); adc_gpio_init(CART_OK); adc_select_input(0);
  sleep_ms(100);
  board = (gpio_get(ID0) ? 0 : 1) + (gpio_get(ID1) ? 0 : 2);   // the circuit board tells the program which reader it is
  read_it();
  tusb_init();
  bool was = false; absolute_time_t since = get_absolute_time();
  for (;;) {
    tud_task();
    uint32_t ms = to_ms_since_boot(get_absolute_time());
    gpio_put(LED, fault ? ms / 100 & 1 : result.nfiles ? 1 : ms / 700 & 1);   // on: read.  slow blink: nothing.  fast blink: power
    bool now = !gpio_get(BUTTON);
    if (now != was && absolute_time_diff_us(since, get_absolute_time()) > 30000) {
      was = now; since = get_absolute_time();
      if (now) {
        force = (force + 1) % cart_forced_types(board);
        tud_disconnect(); gpio_put(LED, 0); read_it(); sleep_ms(500); tud_connect();
      }
    }
  }
}

// ------------------------------------------------------------- USB
void tud_msc_inquiry_cb(uint8_t lun, uint8_t v[8], uint8_t p[16], uint8_t r[4]) {
  (void)lun; memcpy(v, "CalicOS ", 8); memcpy(p, "Cartridge reader", 16); memcpy(r, "0.1 ", 4);
}
bool tud_msc_test_unit_ready_cb(uint8_t lun) { (void)lun; return true; }
void tud_msc_capacity_cb(uint8_t lun, uint32_t *n, uint16_t *size) { (void)lun; *n = disk_blocks(); *size = DISK_BLOCK; }
bool tud_msc_start_stop_cb(uint8_t lun, uint8_t pc, bool start, bool eject) { (void)lun; (void)pc; (void)start; (void)eject; return true; }
bool tud_msc_is_writable_cb(uint8_t lun) { (void)lun; return false; }
int32_t tud_msc_read10_cb(uint8_t lun, uint32_t lba, uint32_t offset, void *buf, uint32_t n) {
  (void)lun; static uint8_t b[DISK_BLOCK]; uint8_t *o = buf; uint32_t left = n;
  if (lba >= disk_blocks()) return -1;
  lba += offset / DISK_BLOCK; offset %= DISK_BLOCK;
  while (left) { uint32_t k = DISK_BLOCK - offset; if (k > left) k = left; disk_block(lba++, b); memcpy(o, b + offset, k); o += k; left -= k; offset = 0; }
  return n;
}
int32_t tud_msc_write10_cb(uint8_t lun, uint32_t lba, uint32_t offset, uint8_t *buf, uint32_t n) { (void)lun; (void)lba; (void)offset; (void)buf; (void)n; return -1; }
int32_t tud_msc_scsi_cb(uint8_t lun, uint8_t const cmd[16], void *buf, uint16_t n) { (void)cmd; (void)buf; (void)n; tud_msc_set_sense(lun, SCSI_SENSE_ILLEGAL_REQUEST, 0x20, 0); return -1; }

// The USB numbers are TinyUSB's, for experiments. Something sold would need its own.
static const tusb_desc_device_t dev = {.bLength = sizeof dev, .bDescriptorType = TUSB_DESC_DEVICE, .bcdUSB = 0x0200, .bMaxPacketSize0 = CFG_TUD_ENDPOINT0_SIZE,
  .idVendor = 0xCAFE, .idProduct = 0x4C52, .bcdDevice = 0x0010, .iManufacturer = 1, .iProduct = 2, .iSerialNumber = 3, .bNumConfigurations = 1};
static const uint8_t conf[] = {TUD_CONFIG_DESCRIPTOR(1, 1, 0, TUD_CONFIG_DESC_LEN + TUD_MSC_DESC_LEN, 0, 500), TUD_MSC_DESCRIPTOR(0, 0, 0x01, 0x81, 64)};
uint8_t const *tud_descriptor_device_cb(void) { return (uint8_t const *)&dev; }
uint8_t const *tud_descriptor_configuration_cb(uint8_t i) { (void)i; return conf; }
uint16_t const *tud_descriptor_string_cb(uint8_t i, uint16_t lang) {
  (void)lang; static uint16_t d[33]; static const char *const s[] = {"", "CalicOS", "Cartridge reader (experimental)", "000000000001"}; int n = 0;
  if (i == 0) { d[1] = 0x0409; n = 1; } else if (i < 4) while (s[i][n] && n < 32) { d[1 + n] = s[i][n]; n++; } else return NULL;
  d[0] = TUSB_DESC_STRING << 8 | (2 * n + 2); return d;
}
