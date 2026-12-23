-- AHB4 bus functional model with a ready/valid command interface.
-- Submit one command at a time. REQ_ADDR is a byte address and REQ_SIZE is log2(bytes).
-- Request and response data are right justified. The model selects the bus byte lanes.
-- Hold REQ_VALID and its payload until REQ_READY. Hold the response until RESP_READY.
-- Response codes: 0 = OK, 1 = invalid command or protocol response, 2 = target error,
-- 3 = AXI decode error. The model waits for bus completion or an explicit reset.
-- The bus pins can connect to the optional reference target included below.
-- Each command runs on the supplied protocol clock.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Convert debug requests into AHB4 transfers.

entity peripheral_dbg_ahb4 is
  port (
    -- AHB4 clock, reset and bus signals.
    hclk     : in    std_logic;
    hreset_n : in    std_logic;

    -- Host command and response channels.
    req_valid  : in    std_logic;
    req_ready  : out   std_logic;
    req_write  : in    std_logic;
    req_addr   : in    std_logic_vector(31 downto 0);
    req_size   : in    std_logic_vector(1 downto 0);
    req_wdata  : in    std_logic_vector(31 downto 0);
    resp_valid : out   std_logic;
    resp_ready : in    std_logic;
    resp_code  : out   std_logic_vector(1 downto 0);
    resp_rdata : out   std_logic_vector(31 downto 0);

    -- Bus master interface, matching the UART target pinout.
    hsel      : out   std_logic;
    haddr     : out   std_logic_vector(31 downto 0);
    htrans    : out   std_logic_vector(1 downto 0);
    hwrite    : out   std_logic;
    hsize     : out   std_logic_vector(2 downto 0);
    hburst    : out   std_logic_vector(2 downto 0);
    hprot     : out   std_logic_vector(3 downto 0);
    hmastlock : out   std_logic;
    hwdata    : out   std_logic_vector(31 downto 0);
    hready    : out   std_logic;
    hrdata    : in    std_logic_vector(31 downto 0);
    hreadyout : in    std_logic;
    hresp     : in    std_logic
  );
end entity peripheral_dbg_ahb4;

-- Track the transaction phase and return the completion status.

architecture model of peripheral_dbg_ahb4 is

  -- Response codes for completed and failed transfers.
  constant OKAY         : std_logic_vector(1 downto 0) := "00";
  constant PROTOCOL     : std_logic_vector(1 downto 0) := "01";
  constant TARGET_ERROR : std_logic_vector(1 downto 0) := "10";

  -- Representation of a bus word.

  subtype word_t is std_logic_vector(31 downto 0);

  -- Byte selection mask for one data word.

  subtype lanes_t is std_logic_vector(3 downto 0);

  -- Command and response phases.

  type state_t is (STATE_IDLE, STATE_RESPONSE, STATE_ADDRESS_PHASE, STATE_DATA_PHASE);

  -- Command phase and saved transfer information.
  signal state         : state_t;
  signal address       : std_logic_vector(32 - 1 downto 0);
  signal size_code     : std_logic_vector(2 - 1 downto 0);
  signal payload       : std_logic_vector(32 - 1 downto 0);
  signal response_code : std_logic_vector(2 - 1 downto 0);
  signal response_data : std_logic_vector(32 - 1 downto 0);
  signal write_request : std_logic;

  -- Limit the payload to the requested transfer width.

  function data_mask (
    -- Transfer size encoding.
    size : std_logic_vector(1 downto 0)
  ) return word_t is
  begin

    case size is

      when "00" => return x"000000FF";

      when "01" => return x"0000FFFF";

      when others => return x"FFFFFFFF";

    end case;

  end function data_mask;

  -- Align the addressed bytes to the low end of the word.

  function unpack_data (
    -- Transfer fields used for address or payload decoding.
    data : word_t;
    addr : word_t;
    size : std_logic_vector(1 downto 0)
  ) return word_t is
  begin

    return std_logic_vector(shift_right(unsigned(data), 8 * to_integer(unsigned(addr(1 downto 0)))))
               and data_mask(size);

  end function unpack_data;

  -- Check transfer size, alignment and payload constraints.

  function valid_command (
    -- Transfer fields used for address or payload decoding.
    addr : word_t;
    data : word_t;
    size : std_logic_vector(1 downto 0);
    wr : std_logic
  ) return boolean is
  begin

    return size /= "11" and (size /= "01" or addr(0) = '0') and
               (size /= "10" or addr(1 downto 0) = "00") and
               (wr = '0' or (data and not data_mask(size)) = x"00000000");

  end function valid_command;

begin

  -- In a point-to-point connection, HREADY follows the selected target.
  hready <= hreset_n and hreadyout;

  -- Derive bus outputs from the latched command and the current handshake phase.
  p_drive_bus : process (all)
  begin

    req_ready  <= '0';
    resp_valid <= '0';
    resp_code  <= (others => '0');
    resp_rdata <= (others => '0');
    hsel       <= '0';
    haddr      <= (others => '0');
    htrans     <= (others => '0');
    hwrite     <= '0';
    hsize      <= (others => '0');
    hburst     <= (others => '0');
    hprot      <= (others => '0');
    hmastlock  <= '0';
    hwdata     <= (others => '0');

    if (hreset_n = '1') then

      case state is

        when STATE_IDLE =>

          req_ready <= '1';

        when STATE_RESPONSE =>

          resp_valid <= '1';
          resp_code  <= response_code;
          resp_rdata <= response_data;

        when STATE_ADDRESS_PHASE =>

          -- Keep NONSEQ and its address controls stable until HREADY.
          hsel   <= '1';
          htrans <= "10";
          haddr  <= address;
          hwrite <= write_request;
          hsize  <= '0' & size_code;

        when STATE_DATA_PHASE =>

          hwdata <= payload;

      end case;

    end if;

  end process p_drive_bus;

  -- Latch an accepted command once and retain its response until consumed.
  p_registers : process (hclk)
  begin

    if rising_edge(hclk) then
      if (hreset_n = '0') then
        state         <= STATE_IDLE;
        address       <= "00000000000000000000000000000000";
        size_code     <= "00";
        payload       <= "00000000000000000000000000000000";
        response_code <= OKAY;
        response_data <= "00000000000000000000000000000000";
        write_request <= '0';
      else

        case state is

          when STATE_IDLE =>

            if (req_valid = '1') then
              if valid_command(req_addr, req_wdata, req_size, req_write) then
                address       <= req_addr;
                size_code     <= req_size;
                payload       <= std_logic_vector(shift_left(unsigned(req_wdata),
                                                             8 * to_integer(unsigned(req_addr(1 downto 0)))));
                write_request <= req_write;
                state         <= STATE_ADDRESS_PHASE;
              else
                response_code <= PROTOCOL;
                response_data <= (others => '0');
                state         <= STATE_RESPONSE;
              end if;
            end if;

          when STATE_RESPONSE =>

            if (resp_ready = '1') then
              state <= STATE_IDLE;
            end if;

          when STATE_ADDRESS_PHASE =>

            if (hreadyout = '1') then
              state <= STATE_DATA_PHASE;
            end if;

          when STATE_DATA_PHASE =>

            -- Sample ERROR only on the completing cycle of the AHB response.
            if (hreadyout = '1') then
              if (hresp = '1') then
                response_code <= TARGET_ERROR;
                response_data <= (others => '0');
                state         <= STATE_RESPONSE;
              else
                if (write_request = '1') then
                  response_code <= OKAY;
                  response_data <= (others => '0');
                  state         <= STATE_RESPONSE;
                else
                  response_code <= OKAY;
                  response_data <= unpack_data(hrdata, address, size_code);
                  state         <= STATE_RESPONSE;
                end if;
              end if;
            end if;

        end case;

      end if;
    end if;

  end process p_registers;

end architecture model;

-- Optional AHB4 reference target for the BFM.
-- The default window contains eight 32-bit registers. Reset clears their contents.
-- The bus address and byte lanes follow the UART slave interface.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Model a memory window accessed through AHB4.

entity peripheral_bfm_target_ahb4 is
  generic (
    -- Memory addressing and storage capacity.
    DEPTH_WORDS : positive              := 8;
    BASE_ADDR   : unsigned(31 downto 0) := x"00000000"
  );
  port (
    -- AHB4 clock, reset and bus signals.
    hclk     : in    std_logic;
    hreset_n : in    std_logic;

    -- AHB4 address and control phase.
    hsel      : in    std_logic;
    haddr     : in    std_logic_vector(31 downto 0);
    htrans    : in    std_logic_vector(1 downto 0);
    hwrite    : in    std_logic;
    hsize     : in    std_logic_vector(2 downto 0);
    hburst    : in    std_logic_vector(2 downto 0);
    hprot     : in    std_logic_vector(3 downto 0);
    hmastlock : in    std_logic;

    -- AHB4 data phase and response.
    hwdata    : in    std_logic_vector(31 downto 0);
    hready    : in    std_logic;
    hrdata    : out   std_logic_vector(31 downto 0);
    hreadyout : out   std_logic;
    hresp     : out   std_logic
  );
end entity peripheral_bfm_target_ahb4;

-- Stage memory updates until the bus transfer completes.

architecture rtl of peripheral_bfm_target_ahb4 is

  -- Byte span covered by the modeled memory.
  constant WINDOW_SIZE : positive := DEPTH_WORDS * 4;

  -- Response codes for completed and failed transfers.
  constant RESP_OKAY   : integer := 0;
  constant RESP_SLVERR : integer := 2;
  constant RESP_DECERR : integer := 3;

  -- Bus protocol encodings.
  constant HTRANS_NONSEQ : integer := 2;

  -- Representation of a bus word.

  subtype word_t is unsigned(31 downto 0);

  -- Addressable words in the target memory.

  type ram_t is array (0 to DEPTH_WORDS - 1) of word_t;

  -- State carried between clock edges.

  type state_t is record
    -- One staged write. A bus adapter commits it only when the transfer completes.
    write_index : integer;
    write_mask  : integer;
    write_data  : word_t;

    -- Transaction state for the bus interface.
    -- Saved AHB4 address phase and error response state.
    pending     : integer;
    address     : word_t;
    wr          : integer;
    size        : integer;
    error_phase : integer;
  end record;

  -- Data and error returned by an access.

  type result_t is record
    -- Read data and error indicator.
    data : word_t;
    err  : integer;
  end record;

  -- The reference register bank is cleared by the bus clock during reset.
  signal ram : ram_t;

  -- Candidate data phase result and error flag.
  signal data_trial : state_t;
  signal data_error : boolean;

  -- Represent an integer as an unsigned bus word.

  function word (
    -- Integer input to the conversion.
    n : integer
  ) return word_t is
  begin

    return to_unsigned(n, 32);

  end function word;

  -- Shift a word left by the requested number of bits.

  function shl (
    -- Operands for the bit calculation.
    v : word_t;
    n : integer
  ) return word_t is
  begin

    return shift_left(v, n);

  end function shl;

  -- Compute a power of two for bit selection.

  function pow2 (
    -- Exponent for the bit weight.
    n : integer
  ) return integer is
  begin

    return to_integer(shift_left(to_unsigned(1, 32), n));

  end function pow2;

  -- Extract an unsigned field by position and width.

  function field (
    -- Operands for the bit calculation.
    v : word_t;
    lo : integer;
    width : integer
  ) return integer is
  begin

    return to_integer(shift_right(v, lo) and to_unsigned(pow2(width) - 1, 32));

  end function field;

  -- Test a selected bit in the integer operand.

  function bitval (
    -- Operands for the bit calculation.
    n : integer;
    k : integer
  ) return integer is
  begin

    return to_integer(shift_right(to_unsigned(n, 32), k) and to_unsigned(1, 32));

  end function bitval;

  -- Test a selected bit in the integer operand.

  function has (
    -- Operands for the bit calculation.
    n : integer;
    k : integer
  ) return boolean is
  begin

    return bitval(n, k) = 1;

  end function has;

  -- Select the byte lanes covered by the transfer.

  function byte_mask (
    -- Mask of enabled byte lanes.
    m : integer
  ) return word_t is

    -- Working value for the conversion.
    variable v : word_t;

  begin

    v := word(0);

    for element_index in 0 to 4 - 1 loop

      if has(m, element_index) then
        v := (v or shl(word(255), (8 * element_index)));
      end if;

    end loop;

    return v;

  end function byte_mask;

  -- Combine the integer operands bit by bit.

  function iand (
    -- Operands for the bit calculation.
    a : integer;
    b : integer
  ) return integer is
  begin

    return to_integer(to_unsigned(a, 32) and to_unsigned(b, 32));

  end function iand;

  -- Select the byte lanes covered by the transfer.

  function lanes (
    -- Transfer fields used for address or payload decoding.
    addr : word_t;
    size : integer
  ) return integer is

    -- Least significant bit position.
    variable lo : integer;
    variable n  : integer;

  begin

    if ((size < 0) or (size > 2)) then
      return 0;
    end if;

    lo := field(addr, 0, 2);
    n  := pow2(size);

    if (iand(lo, (n - 1)) /= 0) then
      return 0;
    end if;

    return ((pow2(n) - 1) * pow2(lo));

  end function lanes;

  -- Convert a single bit between logic and integer representations.

  function bit_in (
    -- Value to convert.
    v : std_logic
  ) return integer is
  begin

    if v = '1' then
      return 1;
    end if;

    return 0;

  end function bit_in;

  -- Convert a single bit between logic and integer representations.

  function bit_out (
    -- Value to convert.
    v : integer
  ) return std_logic is
  begin

    if v /= 0 then
      return '1';
    end if;

    return '0';

  end function bit_out;

  -- Decode byte addresses inside the exact memory window, even for a non-power-of-two depth.
  -- The base-address check prevents address-space wrap in the decoded window.

  function decode (
    -- Address of the requested register.
    addr : word_t
  ) return integer is

    -- Address decoding and word selection.
    variable delta : word_t;

  begin

    delta := addr - BASE_ADDR;

    if delta >= word(WINDOW_SIZE) then
      return -1;
    end if;

    return to_integer(delta) / 4;

  end function decode;

  -- Service one read or stage one byte-enabled write to the single memory port.
  -- The bus adapter separately checks protocol-specific alignment and strobes.

  procedure access_ram (
    -- Working copy of the modeled state.
    variable s : inout state_t;
    -- Storage read by the transaction model.
    signal contents : in ram_t;
    -- Transfer fields used for address or payload decoding.
    addr : in word_t;
    wr   : in integer;
    data : in word_t;
    mask : in integer;
    -- Intermediate result of the operation.
    variable result : out result_t
  ) is

    -- Address decoding and word selection.
    variable index : integer;

  begin

    result := (data => word(0), err => RESP_OKAY);
    index  := decode(addr);

    if index < 0 then
      result.err := RESP_DECERR;
    elsif wr = 0 then
      result.data := contents(index) and byte_mask(mask);
    else
      s.write_index := index;
      s.write_mask  := mask;
      s.write_data  := data;
    end if;

  end procedure access_ram;

  -- Construct the initial state for reset and elaboration.

  function reset_state return state_t is

    -- Working copy of the modeled state.
    variable s : state_t;

  begin

    s.write_index := 0;
    s.write_mask  := 0;
    s.write_data  := word(0);
    s.pending     := 0;
    s.address     := word(0);
    s.wr          := 0;
    s.size        := 0;
    s.error_phase := 0;
    return s;

  end function reset_state;

  -- Registered state and its combinational successor.
  signal current_state : state_t := reset_state;
  signal next_state    : state_t := reset_state;

begin

  -- Validate the complete RAM window.
  a_base_alignment : assert BASE_ADDR(1 downto 0) = "00"
    report "BASE_ADDR must be word aligned" severity failure;
  -- Keep the entire address window within the bus range.
  a_base_address_range : assert BASE_ADDR <= unsigned'(x"FFFFFFFF") - word(WINDOW_SIZE - 1)
    report "RAM window exceeds the address space" severity failure;

  -- Commit only the selected lanes at the clock edge. Read data is captured
  -- by the bus adapter where the protocol requires a buffered response.
  p_memory_write : process (hclk)
  begin

    if rising_edge(hclk) then
      if hreset_n = '0' then
        ram <= (others => (others => '0'));
      else

        for lane in 0 to 3 loop

          if has(next_state.write_mask, lane) then
            ram(next_state.write_index)(8 * lane + 7 downto 8 * lane) <=
                                                                         next_state.write_data(8 * lane + 7 downto 8 * lane);
          end if;

        end loop;

      end if;
    end if;

  end process p_memory_write;

  -- Generate the local response without reading the global HREADY feedback.
  p_data_response : process (all)

    -- Working copy of the modeled state.
    variable trial  : state_t;
    variable result : result_t;
    variable mask   : integer;

  begin

    trial            := current_state;
    trial.write_mask := 0;
    result           := (data => (others => '0'), err => RESP_OKAY);
    hrdata           <= (others => '0');
    hresp            <= '0';
    hreadyout        <= hreset_n;
    data_error       <= false;

    if hreset_n = '1' and current_state.pending /= 0 then
      if current_state.error_phase /= 0 then
        hresp <= '1';
      else
        mask := lanes(current_state.address, current_state.size);
        if mask = 0 then
          result.err := RESP_SLVERR;
        else
          access_ram(trial, ram, current_state.address, current_state.wr, unsigned(hwdata), mask, result);
        end if;
        if result.err /= RESP_OKAY then
          data_error <= true;
          hresp      <= '1';
          hreadyout  <= '0';
        else
          hrdata <= std_logic_vector(result.data);
        end if;
      end if;
    end if;

    data_trial <= trial;

  end process p_data_response;

  -- Stage the write only when HREADY completes the data phase.
  p_next_logic : process (all)

    -- Working copy of the modeled state.
    variable s : state_t;

  begin

    s            := current_state;
    s.write_mask := 0;

    if hreset_n = '0' then
      s := reset_state;
    else
      if current_state.pending /= 0 then
        if current_state.error_phase /= 0 then
          if hready = '1' then
            s.pending     := 0;
            s.error_phase := 0;
          end if;
        elsif data_error then
          s.error_phase := 1;
        elsif hready = '1' then
          s         := data_trial;
          s.pending := 0;
        end if;
      end if;

      -- A successful data phase may also accept the next address.
      if hready = '1' and hreadyout = '1' and hsel = '1' and htrans(1) = '1' then
        s.pending     := 1;
        s.address     := unsigned(haddr);
        s.wr          := bit_in(hwrite);
        s.size        := to_integer(unsigned(hsize));
        s.error_phase := 0;
      end if;
    end if;

    next_state <= s;

  end process p_next_logic;

  -- Commit the next state on the clock edge and apply the interface reset.
  p_registers : process (hclk, hreset_n)
  begin

    if hreset_n = '0' then
      current_state <= reset_state;
    elsif rising_edge(hclk) then
      current_state <= next_state;
    end if;

  end process p_registers;

end architecture rtl;
