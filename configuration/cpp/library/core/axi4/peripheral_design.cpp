// Copyright (c) 2020-2024 by the author(s)                                      //
//                                                                               //
// Permission is hereby granted, free of charge, to any person obtaining a copy  //
// of this software and associated documentation files (the "Software"), to deal //
// in the Software without restriction, including without limitation the rights  //
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell     //
// copies of the Software, and to permit persons to whom the Software is         //
// furnished to do so, subject to the following conditions:                      //
//                                                                               //
// The above copyright notice and this permission notice shall be included in    //
// all copies or substantial portions of the Software.                           //
//                                                                               //
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR    //
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,      //
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE   //
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER        //
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, //
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN     //
// THE SOFTWARE.                                                                 //
//                                                                               //
// ============================================================================= //
// Author(s):                                                                    //
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>                           //
//                                                                               //
///////////////////////////////////////////////////////////////////////////////////


#include "peripheral_design.hpp"

#include <algorithm>
#include <stdexcept>
#include <vector>

namespace mpsoc
{
namespace uart
{
namespace axi4
{

namespace detail
{
struct AxiBurst {
    bool active, valid;
    std::uint32_t address;
    unsigned count, index, size, type, id;
    Status error;
};
struct BusState {
    struct AxiBurst aw, ar;
    bool wbuf, last, bvalid, rvalid, rlast;
    unsigned strobe, bid, rid;
    Status bresp, rresp;
    std::uint32_t wdata, rdata;
};

enum RxPhase { RX_IDLE, RX_START, RX_DATA, RX_PARITY, RX_STOP, RX_WAIT_HIGH };
struct CoreState {
    std::vector<std::uint32_t> rx_fifo;
    std::vector<std::uint16_t> tx_fifo;
    std::size_t tx_head, tx_count, rx_head, rx_count;
    std::uint32_t baud, control, irq_enable, errors;
    unsigned data_bits, parity, stop_bits;
    bool tx, rx_bad_parity, rx_bad_stop;
    unsigned tx_frame, tx_bits, tx_index, rx_data, rx_index, rx_stops;
    std::uint64_t tx_time, rx_time;
    RxPhase rx_state;
};

struct ModelState {
    Config config;
    CoreState core;
    std::vector<BusState> ports;
    std::uint64_t cycle;
    std::uint64_t window;
};

/* Expand four byte enables to the corresponding little-endian data lanes. */
static std::uint32_t byte_mask(unsigned strobe)
{
    std::uint32_t mask = 0;
    for (unsigned lane = 0; lane < 4; ++lane) {
        if (strobe & (1u << lane))
            mask |= UINT32_C(0xff) << (8 * lane);
    }
    return mask;
}

/* Convert a naturally aligned size code into a nonzero byte-lane mask. */
static unsigned lanes(std::uint64_t address, unsigned size)
{
    if (size > 2 || address > UINT32_MAX)
        return 0;
    unsigned bytes = 1u << size;
    if (address & (bytes - 1))
        return 0;
    return ((1u << bytes) - 1) << (address & 3);
}

static bool in_window(const ModelState *m, std::uint32_t address);
static Status drive_transfer(ModelState *m, bool write, std::uint32_t address, unsigned size,
                             unsigned mask, std::uint32_t *value);
static Status read_word(ModelState *m, std::uint32_t address, unsigned strobe, bool commit,
                        std::uint32_t *value);
static Status write_word(ModelState *m, std::uint32_t address, unsigned strobe, std::uint32_t data);

enum { PARITY_ERROR = 1, FRAMING_ERROR = 2, RX_OVERRUN = 4, TX_OVERFLOW = 8 };

static bool core_init(ModelState *m)
{
    const Config *c = &m->config;
    if (!c->baud_rate || c->clock_hz < static_cast<std::uint64_t>(8) * c->baud_rate ||
        c->data_bits < 5 || c->data_bits > 9 || c->parity > 2 || c->stop_bits < 1 ||
        c->stop_bits > 2 || !c->tx_depth || c->tx_depth > 65535 || !c->rx_depth ||
        c->rx_depth > 65535)
        return false;
    m->window = 36;
    m->core.tx_fifo.resize(c->tx_depth);
    m->core.rx_fifo.resize(c->rx_depth);
    return true;
}

/* Abort partial frames while keeping queued words available. */
static void abort_tx(CoreState *c)
{
    c->tx = true;
    c->tx_bits = c->tx_index = 0;
    c->tx_time = 0;
}

static void abort_rx(CoreState *c)
{
    c->rx_state = RX_IDLE;
    c->rx_data = c->rx_index = c->rx_stops = 0;
    c->rx_time = 0;
    c->rx_bad_parity = c->rx_bad_stop = false;
}

static void core_reset(ModelState *m)
{
    CoreState *c = &m->core;
    c->tx_head = c->tx_count = c->rx_head = c->rx_count = 0;
    c->control = UART_TX_ENABLE | UART_RX_ENABLE;
    c->irq_enable = c->errors = 0;
    c->baud = m->config.baud_rate;
    c->data_bits = m->config.data_bits;
    c->parity = m->config.parity;
    c->stop_bits = m->config.stop_bits;
    abort_tx(c);
    abort_rx(c);
}

static bool tx_idle(const CoreState *c)
{
    return !c->tx_bits && !c->tx_count;
}

static unsigned irq_status(const CoreState *c)
{
    return (c->rx_count != 0) | ((!c->tx_count) << 1) | (tx_idle(c) << 2) | ((c->errors != 0) << 3);
}

/* Pack FIFO state and serial activity into the status register. */
static unsigned uart_status(const ModelState *m)
{
    const CoreState *c = &m->core;
    const bool rx_busy = c->rx_state != RX_IDLE && c->rx_state != RX_WAIT_HIGH;
    return (c->rx_count != 0) | ((c->tx_count < m->config.tx_depth) << 1) | ((!c->tx_count) << 2) |
           ((c->tx_bits != 0) << 3) | (rx_busy << 4) | ((c->rx_count == m->config.rx_depth) << 5) |
           ((c->errors != 0) << 6) | (tx_idle(c) << 7);
}

static Status core_read(ModelState *m, std::uint32_t offset, unsigned strobe, bool commit,
                        std::uint32_t *value)
{
    CoreState *c = &m->core;
    switch (offset) {
    case UART_DATA:
        if (c->rx_count) {
            *value = c->rx_fifo[c->rx_head];
            if (commit && strobe) {
                c->rx_head = (c->rx_head + 1) % m->config.rx_depth;
                --c->rx_count;
            }
        } else {
            *value = 0;
        }
        break;
    case UART_STATUS:
        *value = uart_status(m);
        break;
    case UART_CONTROL:
        *value = c->control;
        break;
    case UART_BAUD:
        *value = c->baud;
        break;
    case UART_FRAME:
        *value = c->data_bits | (c->parity << 4) | ((c->stop_bits - 1) << 6);
        break;
    case UART_IRQ_ENABLE:
        *value = c->irq_enable;
        break;
    case UART_IRQ_STATUS:
        *value = irq_status(c);
        break;
    case UART_FIFO_LEVEL:
        *value = static_cast<std::uint32_t>(c->tx_count) |
                 (static_cast<std::uint32_t>(c->rx_count) << 16);
        break;
    case UART_ERRORS:
        *value = c->errors;
        break;
    }
    return PERIPHERAL_OK;
}

/* Apply byte enables, maintain FIFO side effects, and protect active frame timing. */
static Status core_write(ModelState *m, std::uint32_t offset, unsigned strobe, std::uint32_t data)
{
    if (!strobe)
        return PERIPHERAL_OK;
    CoreState *c = &m->core;
    const std::uint32_t mask = byte_mask(strobe);
    if (offset == UART_DATA) {
        if (strobe & (c->data_bits <= 8 ? 1 : 3)) {
            if (c->tx_count == m->config.tx_depth) {
                c->errors |= TX_OVERFLOW;
            } else {
                c->tx_fifo[(c->tx_head + c->tx_count) % m->config.tx_depth] =
                    (std::uint16_t)(data & mask & ((1u << c->data_bits) - 1));
                ++c->tx_count;
            }
        }
        return PERIPHERAL_OK;
    }
    std::uint32_t old = 0;
    core_read(m, offset, 15, false, &old);
    std::uint32_t value = (old & ~mask) | (data & mask);
    switch (offset) {
    case UART_CONTROL:
        if (value & ~UINT32_C(7))
            return PERIPHERAL_ACCESS_ERROR;
        c->control = value;
        if (!(value & UART_TX_ENABLE))
            abort_tx(c);
        if (!(value & UART_RX_ENABLE))
            abort_rx(c);
        break;
    case UART_BAUD:
    case UART_FRAME:
        if (!tx_idle(c) || c->rx_state != RX_IDLE || c->rx_count)
            return PERIPHERAL_ACCESS_ERROR;
        if (offset == UART_BAUD) {
            if (!value || m->config.clock_hz < static_cast<std::uint64_t>(8) * value)
                return PERIPHERAL_ACCESS_ERROR;
            c->baud = value;
        } else {
            unsigned width = value & 15;
            unsigned parity = (value >> 4) & 3;
            if (value & ~UINT32_C(127) || width < 5 || width > 9 || parity > 2)
                return PERIPHERAL_ACCESS_ERROR;
            c->data_bits = width;
            c->parity = parity;
            c->stop_bits = 1 + ((value >> 6) & 1);
        }
        abort_tx(c);
        abort_rx(c);
        break;
    case UART_IRQ_ENABLE:
        c->irq_enable = value & 15;
        break;
    case UART_ERRORS:
        c->errors &= ~(data & mask & 15);
        break;
    default:
        return PERIPHERAL_ACCESS_ERROR;
    }
    return PERIPHERAL_OK;
}

static unsigned parity_bit(unsigned data, unsigned parity)
{
    unsigned result = parity == 2;
    while (data) {
        result ^= data & 1;
        data >>= 1;
    }
    return result;
}

/* Pack the low start bit, LSB-first payload, optional parity and high stop bits. */
static void start_tx(ModelState *m)
{
    CoreState *c = &m->core;
    unsigned word = c->tx_fifo[c->tx_head];
    c->tx_head = (c->tx_head + 1) % m->config.tx_depth;
    --c->tx_count;
    c->tx_frame = word << 1;
    c->tx_bits = 1 + c->data_bits;
    if (c->parity)
        c->tx_frame |= parity_bit(word, c->parity) << c->tx_bits++;
    c->tx_frame |= ((1u << c->stop_bits) - 1) << c->tx_bits;
    c->tx_bits += c->stop_bits;
    c->tx_index = 0;
    c->tx = false;
}

/* Preserve fractional baud phase across consecutive frames. */
static void tick_tx(ModelState *m)
{
    CoreState *c = &m->core;
    if (!(c->control & UART_TX_ENABLE))
        return;
    if (!c->tx_bits) {
        if (c->tx_count) {
            c->tx_time = 0;
            start_tx(m);
        }
        return;
    }
    c->tx_time += c->baud;
    if (c->tx_time < m->config.clock_hz)
        return;
    c->tx_time -= m->config.clock_hz;
    if (++c->tx_index < c->tx_bits)
        c->tx = ((c->tx_frame >> c->tx_index) & 1) != 0;
    else if (c->tx_count)
        start_tx(m);
    else
        abort_tx(c);
}

static void finish_rx(ModelState *m, bool line)
{
    CoreState *c = &m->core;
    if (c->rx_bad_parity)
        c->errors |= PARITY_ERROR;
    if (c->rx_bad_stop)
        c->errors |= FRAMING_ERROR;
    if (c->rx_count == m->config.rx_depth) {
        c->errors |= RX_OVERRUN;
    } else {
        std::uint32_t entry =
            UINT32_C(0x80000000) | c->rx_data | (c->rx_bad_parity << 9) | (c->rx_bad_stop << 10);
        c->rx_fifo[(c->rx_head + c->rx_count) % m->config.rx_depth] = entry;
        ++c->rx_count;
    }
    abort_rx(c);
    if (!line)
        c->rx_state = RX_WAIT_HIGH;
}

/* Validate the start bit at half a bit time, then sample subsequent bit centers. */
static void tick_rx(ModelState *m, bool line)
{
    CoreState *c = &m->core;
    if (!(c->control & UART_RX_ENABLE))
        return;
    if (c->rx_state == RX_WAIT_HIGH) {
        if (line)
            c->rx_state = RX_IDLE;
        return;
    }
    if (c->rx_state == RX_IDLE) {
        if (!line) {
            abort_rx(c);
            c->rx_state = RX_START;
        }
        return;
    }
    c->rx_time += static_cast<std::uint64_t>(2) * c->baud;
    std::uint64_t threshold =
        static_cast<std::uint64_t>(m->config.clock_hz) * (c->rx_state == RX_START ? 1 : 2);
    if (c->rx_time < threshold)
        return;
    c->rx_time -= threshold;
    switch (c->rx_state) {
    case RX_START:
        if (line)
            abort_rx(c);
        else
            c->rx_state = RX_DATA;
        break;
    case RX_DATA:
        c->rx_data |= static_cast<unsigned>(line) << c->rx_index;
        if (++c->rx_index == c->data_bits)
            c->rx_state = c->parity ? RX_PARITY : RX_STOP;
        break;
    case RX_PARITY:
        c->rx_bad_parity = line != (parity_bit(c->rx_data, c->parity) != 0);
        c->rx_state = RX_STOP;
        break;
    case RX_STOP:
        c->rx_bad_stop |= !line;
        if (++c->rx_stops == c->stop_bits)
            finish_rx(m, line);
        break;
    default:
        break;
    }
}

static void core_before(ModelState *m, const Input *i, Output *o)
{
    (void)i;
    o->uart_tx = m->core.tx;
    o->irq = (irq_status(&m->core) & m->core.irq_enable) != 0;
}

/* Loopback samples TX from before the serial state advances. */
static void core_after(ModelState *m, const Input *i, const Output *o)
{
    (void)o;
    tick_rx(m, (m->core.control & UART_LOOPBACK) ? m->core.tx : i->uart_rx);
    tick_tx(m);
}

/* Compute each address from the burst descriptor instead of buffering every beat. */
static std::uint64_t beat_address(const AxiBurst *b, unsigned index)
{
    const std::uint64_t stride = UINT64_C(1) << b->size;
    const std::uint64_t next = static_cast<std::uint64_t>(b->address) + index * stride;
    if (b->type == 0)
        return b->address;
    if (b->type == 2) {
        const std::uint64_t span = b->count * stride;
        const std::uint64_t base = static_cast<std::uint64_t>(b->address) / span * span;
        return base + (next - base) % span;
    }
    return next;
}

static void start_burst(AxiBurst *b, std::uint32_t address, unsigned length, unsigned size,
                        unsigned type, unsigned id, bool lock, unsigned width)
{
    b->active = true;
    b->valid = false;
    b->address = address;
    b->count = length < 256 ? length + 1 : 256;
    b->index = 0;
    b->size = size;
    b->type = type;
    b->id = id;
    b->error = PERIPHERAL_ACCESS_ERROR;
    if (!lanes(address, size) || length > 255 || type > 2 || lock ||
        (width < 32 && id >= (UINT32_C(1) << width)) || (type == 0 && b->count > 16) ||
        (type == 2 && b->count != 2 && b->count != 4 && b->count != 8 && b->count != 16))
        return;
    for (unsigned beat = 0; beat < b->count; ++beat) {
        const std::uint64_t a = beat_address(b, beat);
        if (a / 4096 != address / 4096 || (a + (1u << size) - 1) / 4096 != address / 4096)
            return;
    }
    b->error = PERIPHERAL_OK;
    b->valid = true;
}

/* A one-beat elastic W buffer allows write data to arrive before its address. */
static void bus_tick(ModelState *m, BusState *s, const Input *i, Output *o)
{
    if (i->reset)
        return;
    o->awready = !s->aw.active && !s->bvalid;
    o->wready = !s->wbuf && !s->bvalid;
    o->arready = !s->ar.active && !s->rvalid;
    o->bvalid = s->bvalid;
    o->rvalid = s->rvalid;
    if (s->bvalid) {
        o->bid = s->bid;
        o->bresp = s->bresp;
        if (i->bready)
            s->bvalid = false;
    }
    if (s->rvalid) {
        o->rid = s->rid;
        o->rdata = s->rdata;
        o->rresp = s->rresp;
        o->rlast = s->rlast;
        if (i->rready) {
            if (s->rlast)
                s->ar.active = false;
            s->rvalid = false;
        }
    }
    if (i->awvalid && o->awready)
        start_burst(&s->aw, i->awaddr, i->awlen, i->awsize, i->awburst, i->awid, i->awlock,
                    m->config.id_width);
    if (i->arvalid && o->arready)
        start_burst(&s->ar, i->araddr, i->arlen, i->arsize, i->arburst, i->arid, i->arlock,
                    m->config.id_width);
    if (i->wvalid && o->wready) {
        s->wbuf = true;
        s->wdata = i->wdata;
        s->strobe = i->wstrb;
        s->last = i->wlast;
    }
    if (s->aw.active && s->wbuf) {
        AxiBurst *b = &s->aw;
        const bool final = b->index + 1 == b->count;
        Status status = PERIPHERAL_OK;
        /* Keep processing valid beats after a prior per-beat error. */
        if (final != s->last) {
            status = PERIPHERAL_ACCESS_ERROR;
        } else if (b->valid) {
            const std::uint32_t address = static_cast<std::uint32_t>(beat_address(b, b->index));
            const unsigned select = lanes(address, b->size);
            status = (s->strobe & ~select) ? PERIPHERAL_ACCESS_ERROR
                                           : write_word(m, address, s->strobe, s->wdata);
        }
        if (status > b->error)
            b->error = status;
        ++b->index;
        s->wbuf = false;
        if (final || s->last) {
            b->active = false;
            s->bvalid = true;
            s->bid = b->id;
            s->bresp = b->error;
        }
    }
    if (s->ar.active && !s->rvalid) {
        AxiBurst *b = &s->ar;
        s->rdata = 0;
        s->rresp = b->error;
        if (b->error == PERIPHERAL_OK) {
            const std::uint32_t address = static_cast<std::uint32_t>(beat_address(b, b->index));
            s->rresp = read_word(m, address, lanes(address, b->size), true, &s->rdata);
        }
        s->rvalid = true;
        s->rlast = ++b->index == b->count;
        s->rid = b->id;
    }
}

/* Keep unmapped addresses distinct from access errors for protocols with both codes. */
static bool in_window(const ModelState *m, std::uint32_t address)
{
    return address >= m->config.base_addr && address - m->config.base_addr < m->window;
}

static Status read_word(ModelState *m, std::uint32_t address, unsigned strobe, bool commit,
                        std::uint32_t *value)
{
    *value = 0;
    if (!in_window(m, address))
        return PERIPHERAL_DECODE_ERROR;
    if (strobe > 15)
        return PERIPHERAL_ACCESS_ERROR;
    const std::uint32_t offset = (address - m->config.base_addr) & ~UINT32_C(3);
    Status status = core_read(m, offset, strobe, commit, value);
    *value &= byte_mask(strobe);
    return status;
}

static Status write_word(ModelState *m, std::uint32_t address, unsigned strobe, std::uint32_t data)
{
    if (!in_window(m, address))
        return PERIPHERAL_DECODE_ERROR;
    if (strobe > 15)
        return PERIPHERAL_ACCESS_ERROR;
    const std::uint32_t offset = (address - m->config.base_addr) & ~UINT32_C(3);
    return core_write(m, offset, strobe, data);
}

static Output tick(ModelState *m, const Input &i)
{
    const bool reset = i.reset;
    auto *s = &m->ports.front();
    if (reset) {
        std::fill(m->ports.begin(), m->ports.end(), BusState{});
        core_reset(m);
    }
    Output o{};
    core_before(m, &i, &o);
    bus_tick(m, s, &i, &o);
    if (!reset)
        core_after(m, &i, &o);
    ++m->cycle;
    return o;
}

static Status transfer(ModelState *m, bool write, std::uint32_t offset, unsigned bytes,
                       std::uint32_t *value)
{
    if (bytes != 1 && bytes != 2 && bytes != 4)
        return PERIPHERAL_ACCESS_ERROR;
    std::uint64_t address = static_cast<std::uint64_t>(m->config.base_addr) + offset;
    unsigned size = bytes == 4 ? 2 : bytes - 1;
    unsigned mask = lanes(address, size);
    if (!mask || (write && bytes < 4 && *value > ((1u << (8 * bytes)) - 1)))
        return PERIPHERAL_ACCESS_ERROR;

    const unsigned shift = 8 * (address & 3);
    std::uint32_t data = write ? *value << shift : 0;
    Status status =
        drive_transfer(m, write, static_cast<std::uint32_t>(address), size, mask, &data);
    if (status == PERIPHERAL_OK && !write)
        *value = (data & byte_mask(mask)) >> shift;
    return status;
}

static Status drive_transfer(ModelState *m, bool write, std::uint32_t address, unsigned size,
                             unsigned mask, std::uint32_t *value)
{
    Input i{};
    i.uart_rx = true;
    i.awvalid = i.wvalid = write;
    i.arvalid = !write;
    i.awaddr = i.araddr = address;
    i.awsize = i.arsize = size;
    i.awburst = i.arburst = 1;
    i.wlast = true;
    i.wstrb = mask;
    i.wdata = *value;
    i.bready = i.rready = true;
    bool accepted = false;
    for (unsigned cycle = 0; cycle < m->config.timeout; ++cycle) {
        Output o = tick(m, i);
        if (accepted && write && o.bvalid)
            return static_cast<Status>(o.bresp);
        if (accepted && !write && o.rvalid) {
            *value = o.rdata;
            return static_cast<Status>(o.rresp);
        }
        i.awvalid = i.awvalid && !o.awready;
        i.wvalid = i.wvalid && !o.wready;
        i.arvalid = i.arvalid && !o.arready;
        accepted = !i.awvalid && !i.wvalid && !i.arvalid;
    }
    return PERIPHERAL_TIMEOUT;
}

} // namespace detail

Config PeripheralDesign::defaults() noexcept
{
    Config options{};
    options.base_addr = 0;
    options.id_width = 32;
    options.timeout = 32;
    options.clock_hz = 50000000;
    options.baud_rate = 115200;
    options.data_bits = 8;
    options.parity = 0;
    options.stop_bits = 1;
    options.tx_depth = 16;
    options.rx_depth = 16;
    return options;
}

PeripheralDesign::PeripheralDesign(const Config &config) : state_(new detail::ModelState{})
{
    auto *m = state_.get();
    m->config = config;
    if (m->config.base_addr % 4 || m->config.id_width < 1 || m->config.id_width > 32 ||
        !m->config.timeout || !detail::core_init(m) ||
        static_cast<std::uint64_t>(m->config.base_addr) + m->window > UINT64_C(0x100000000))
        throw std::invalid_argument("Invalid peripheral configuration");

    m->ports.resize(1);
    detail::core_reset(m);
}

PeripheralDesign::~PeripheralDesign() = default;

Output PeripheralDesign::tick(const Input &input)
{
    return detail::tick(state_.get(), input);
}

Status PeripheralDesign::transfer(bool write, std::uint32_t offset, unsigned bytes,
                                  std::uint32_t &value)
{
    return detail::transfer(state_.get(), write, offset, bytes, &value);
}

Status PeripheralDesign::peek(std::uint32_t address, std::uint32_t &value) const
{
    return detail::read_word(state_.get(), address, 15, false, &value);
}

std::uint64_t PeripheralDesign::cycle() const noexcept
{
    return state_->cycle;
}

} // namespace axi4
} // namespace uart
} // namespace mpsoc
