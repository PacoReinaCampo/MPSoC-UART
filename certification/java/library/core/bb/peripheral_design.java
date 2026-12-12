// Copyright (c) 2020-2024 by the author(s)
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
// The above copyright notice and this permission notice shall be included in
// all copies or substantial portions of the Software.
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
// THE SOFTWARE.
// Author(s):
// Paco Reina Campo <pacoreinacampo@queenfield.tech>

package bb;

import java.util.ArrayDeque;
import java.util.Deque;

/** UART functional model for the BB certification. */
public final class peripheral_design extends RegisterWindow {
  public peripheral_design() {
    this(384, 50_000_000, 115_200, 16, 16);
  }

  private enum Rx { IDLE, START, DATA, PARITY, STOP, WAIT_HIGH }
  private final int clockHz, initialBaud, txDepth, rxDepth;
  private final Deque<Integer> tx = new ArrayDeque<>();
  private final Deque<Integer> rx = new ArrayDeque<>();
  private int baud, control, format, enable, errors;
  private boolean input = true, output = true;
  private int txBits, txIndex, txCount;
  private long txPhase, rxPhase;
  private Rx rxState;
  private int rxData, rxIndex, stopCount, wordErrors;

  public peripheral_design(long baseAddress, int clockHz, int baud, int txDepth, int rxDepth) {
    super(baseAddress, 36);
    if (baud <= 0 || 8L * baud > clockHz || txDepth < 1 || txDepth > 65535 ||
        rxDepth < 1 || rxDepth > 65535) {
      throw new IllegalArgumentException("Invalid UART clock rate or FIFO depth");
    }
    this.clockHz = clockHz;
    initialBaud = baud;
    this.txDepth = txDepth;
    this.rxDepth = rxDepth;
    reset();
  }

  public void receive(boolean level) { input = level; }
  public boolean transmit() { return output; }
  public boolean irq() { return (conditions() & enable) != 0; }

  private int dataBits() { return format & 15; }
  private int dataMask() { return (1 << dataBits()) - 1; }
  private int parityMode() { return (format >>> 4) & 3; }
  private int stops() { return (format >>> 6) + 1; }
  private int parity(int value) { return (Integer.bitCount(value) & 1) ^ (parityMode() == 2 ? 1 : 0); }
  private boolean txIdle() { return txCount == 0 && tx.isEmpty(); }

  private int conditions() {
    return (!rx.isEmpty() ? 1 : 0) | (tx.isEmpty() ? 2 : 0) | (txIdle() ? 4 : 0) | (errors != 0 ? 8 : 0);
  }

  private void abortTx() {
    txCount = txIndex = 0;
    txPhase = 0;
    output = true;
  }

  private void abortRx() {
    rxState = Rx.IDLE;
    rxPhase = 0;
    rxData = rxIndex = stopCount = wordErrors = 0;
  }

  @Override
  public void reset() {
    baud = initialBaud;
    control = 3;
    format = 8;
    enable = errors = 0;
    tx.clear();
    rx.clear();
    abortTx();
    abortRx();
  }

  private void startTx() {
    int word = tx.removeFirst() & dataMask();
    int parityBits = parityMode() == 0 ? 0 : 1;
    txBits = (word << 1) | (((1 << stops()) - 1) << (1 + dataBits() + parityBits));
    if (parityBits != 0) {
      txBits |= parity(word) << (1 + dataBits());
    }
    txCount = 1 + dataBits() + parityBits + stops();
    txIndex = 0;
    output = false;
  }

  private void advanceTx() {
    if ((control & 1) == 0) {
      return;
    }
    if (txCount == 0) {
      if (!tx.isEmpty()) {
        startTx();
      }
      return;
    }
    // Keep the fractional phase when moving from one queued frame to the next.
    txPhase += baud;
    if (txPhase >= clockHz) {
      txPhase -= clockHz;
      if (++txIndex < txCount) {
        output = ((txBits >>> txIndex) & 1) != 0;
      } else if (!tx.isEmpty()) {
        startTx();
      } else {
        abortTx();
      }
    }
  }

  private void advanceRx(boolean line) {
    if ((control & 2) == 0) {
      return;
    }
    if (rxState == Rx.WAIT_HIGH) {
      if (line) {
        abortRx();
      }
      return;
    }
    if (rxState == Rx.IDLE) {
      if (!line) {
        abortRx();
        rxState = Rx.START;
      }
      return;
    }
    // Sample at the center of the start bit, then one symbol period apart.
    rxPhase += 2L * baud;
    long threshold = rxState == Rx.START ? clockHz : 2L * clockHz;
    if (rxPhase < threshold) {
      return;
    }
    rxPhase -= threshold;
    switch (rxState) {
      case START:
        rxState = line ? Rx.IDLE : Rx.DATA;
        break;
      case DATA:
        if (line) {
          rxData |= 1 << rxIndex;
        }
        if (++rxIndex == dataBits()) {
          rxState = parityMode() == 0 ? Rx.STOP : Rx.PARITY;
        }
        break;
      case PARITY:
        if (line != (parity(rxData) != 0)) {
          wordErrors |= 1;
        }
        rxState = Rx.STOP;
        break;
      case STOP:
        if (!line) {
          wordErrors |= 2;
        }
        if (++stopCount == stops()) {
          errors |= wordErrors;
          if (rx.size() == rxDepth) {
            errors |= 4;
          } else {
            rx.addLast(Integer.MIN_VALUE | (wordErrors << 9) | rxData);
          }
          abortRx();
          if (!line) {
            rxState = Rx.WAIT_HIGH;
          }
        }
        break;
      default: throw new AssertionError(rxState);
    }
  }

  @Override
  public void advance() {
    advanceRx((control & 4) != 0 ? output : input);
    advanceTx();
  }

  @Override
  protected long readRegister(long offset, boolean consume) {
    switch ((int) offset) {
      case 0: return rx.isEmpty() ? 0 : Integer.toUnsignedLong(consume ? rx.removeFirst() : rx.getFirst());
      case 4:
        return (!rx.isEmpty() ? 1 : 0) | (tx.size() < txDepth ? 2 : 0) | (tx.isEmpty() ? 4 : 0) |
            (txCount != 0 ? 8 : 0) | (rxState != Rx.IDLE && rxState != Rx.WAIT_HIGH ? 16 : 0) |
            (rx.size() == rxDepth ? 32 : 0) | (errors != 0 ? 64 : 0) | (txIdle() ? 128 : 0);
      case 8: return control;
      case 12: return baud;
      case 16: return format;
      case 20: return enable;
      case 24: return conditions();
      case 28: return tx.size() | ((long) rx.size() << 16);
      case 32: return errors;
      default: throw new AssertionError(offset);
    }
  }

  @Override
  protected boolean writeRegister(long offset, long data, long mask, boolean commit) {
    long value = merge(readRegister(offset, false), data, mask);
    boolean idle = txIdle() && rxState == Rx.IDLE && rx.isEmpty();
    switch ((int) offset) {
      case 0:
        if (commit && (mask & (dataBits() > 8 ? 65535 : 255)) != 0) {
          if (tx.size() == txDepth) {
            errors |= 8;
          } else {
            tx.addLast((int) (data & mask) & dataMask());
          }
        }
        return true;
      case 8:
        if (value > 7) { return false; }
        if (commit) {
          control = (int) value;
          if ((control & 1) == 0) { abortTx(); }
          if ((control & 2) == 0) { abortRx(); }
        }
        return true;
      case 12:
        if (!idle || value < 1 || value > clockHz / 8) { return false; }
        if (commit) { baud = (int) value; abortTx(); abortRx(); }
        return true;
      case 16:
        if (!idle || value > 127 || (value & 15) < 5 || (value & 15) > 9 || ((value >>> 4) & 3) == 3) {
          return false;
        }
        if (commit) { format = (int) value; abortTx(); abortRx(); }
        return true;
      case 20: if (commit) { enable = (int) value & 15; } return true;
      case 32: if (commit) { errors &= ~(data & mask & 15); } return true;
      default: return false;
    }
  }
}

abstract class RegisterWindow {
  public static final int OKAY = 0;
  public static final int SLVERR = 2;
  public static final int DECERR = 3;
  protected static final long WORD = 0xffff_ffffL;
  protected final long baseAddress;
  private final long windowBytes;

  protected RegisterWindow(long baseAddress, long windowBytes) {
    if (baseAddress < 0 || (baseAddress & 3) != 0 ||
        windowBytes < 4 || windowBytes > 0x1_0000_0000L - baseAddress) {
      throw new IllegalArgumentException("Invalid register window");
    }
    if (baseAddress + windowBytes > 32768) {
      throw new IllegalArgumentException("BackBone window exceeds its address space");
    }
    this.baseAddress = baseAddress;
    this.windowBytes = windowBytes;
  }

  public static final class Response {
    public final long data;
    public final int code;

    Response(long data, int code) {
      this.data = data & WORD;
      this.code = code;
    }
  }

  /** Expand the four byte enables in little-endian order. */
  protected static long byteMask(int lanes) {
    long mask = 0;
    for (int lane = 0; lane < 4; lane++) {
      if ((lanes & (1 << lane)) != 0) {
        mask |= 0xffL << (8 * lane);
      }
    }
    return mask;
  }

  protected static long merge(long oldValue, long data, long mask) {
    return (oldValue & ~mask) | (data & mask);
  }

  protected static int lanes(long address, int size) {
    if (address < 0 || address > WORD || size < 0 || size > 2 ||
        (address & ((1 << size) - 1)) != 0) {
      return 0;
    }
    return ((1 << (1 << size)) - 1) << (address & 3);
  }

  protected boolean mapped(long offset) {
    return true;
  }

  protected boolean validRead(long offset, int lanes) {
    return true;
  }

  protected abstract long readRegister(long offset, boolean consume);
  protected abstract boolean writeRegister(long offset, long data, long mask, boolean commit);
  public abstract void reset();
  public void advance() {}

  /** Inspect or commit an access. Preview can never consume or update peripheral state. */
  public final Response access(long address, boolean write, long data, int strobe, boolean commit) {
    long offset = (address - baseAddress) & ~3L;
    if (address < baseAddress || address >= baseAddress + windowBytes || !mapped(offset)) {
      return new Response(0, DECERR);
    }
    if (strobe < 0 || strobe > 15 || write && (data & ~WORD) != 0) {
      return new Response(0, SLVERR);
    }
    long mask = byteMask(strobe);
    if (!write) {
      if (!validRead(offset, strobe)) {
        return new Response(0, SLVERR);
      }
      return new Response(mask == 0 ? 0 : readRegister(offset, commit) & mask, OKAY);
    }
    return new Response(0, mask == 0 || writeRegister(offset, data, mask, commit) ? OKAY : SLVERR);
  }

  public final long inspect(long offset) {
    Response response = access(baseAddress + offset, false, 0, 15, false);
    if (response.code != OKAY) {
      throw new IllegalArgumentException("Unmapped register");
    }
    return response.data;
  }

  private static boolean isPacketData(long offset) {
    return false;
  }

  private static boolean hasReadSideEffect(long offset) {
    return offset == 0;
  }

  /** BackBone transfers halfwords across two byte lanes and uses a word address. */
  public static final class Bus {
    private final RegisterWindow core;
    private long readAddress = -1, writeAddress = -1;
    private long readHigh, writeLow;
    private final java.util.Map<Long, Long> dataHigh = new java.util.HashMap<>();

    public static final class Output {
      public final int data;
      public final int code;

      Output(long data, int code) {
        this.data = (int) data & 0xffff;
        this.code = code;
      }
    }

    public Bus(RegisterWindow core) {
      this.core = core;
    }

    public Output tick(boolean enable, int address, int data, int strobe, boolean reset) {
      if (reset) {
        readAddress = writeAddress = -1;
        dataHigh.clear();
        core.reset();
        return new Output(0, OKAY);
      }
      core.advance();
      if (!enable) {
        return new Output(0, OKAY);
      }
      if (address < 0 || address >= 16384 || data < 0 || data > 65535 || strobe < 0 || strobe > 3) {
        return new Output(0, SLVERR);
      }
      long aligned = (address & ~1L) << 1;
      boolean high = (address & 1) != 0;
      boolean packet = isPacketData(aligned - core.baseAddress);
      if (strobe != 0) {
        readAddress = -1;
        if (packet) {
          long previousAddress = writeAddress;
          writeAddress = -1;
          if (strobe != 3) {
            return new Output(0, SLVERR);
          }
          if (!high) {
            writeAddress = aligned;
            writeLow = data;
            return new Output(0, OKAY);
          }
          if (previousAddress != aligned) {
            return new Output(0, SLVERR);
          }
          return new Output(0, core.access(aligned, true, (long) data << 16 | writeLow, 15, true).code);
        }
        return new Output(0, core.access(aligned, true, (long) data << (high ? 16 : 0),
            strobe << (high ? 2 : 0), true).code);
      }
      if (high && readAddress == aligned) {
        readAddress = -1;
        return new Output(readHigh, OKAY);
      }
      boolean destructive = hasReadSideEffect(aligned - core.baseAddress);
      if (high && destructive) {
        return new Output(packet ? 0 : dataHigh.getOrDefault(aligned, 0L), packet ? SLVERR : OKAY);
      }
      Response result = core.access(aligned, false, 0, 15, !high);
      if (!high && result.code == OKAY) {
        if (destructive && !packet) {
          dataHigh.put(aligned, result.data >>> 16);
        } else {
          readAddress = aligned;
          readHigh = result.data >>> 16;
        }
      }
      return new Output(result.data >>> (high ? 16 : 0), result.code);
    }
  }
}
