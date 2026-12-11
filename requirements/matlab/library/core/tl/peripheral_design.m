% Cycle-based UART reference model with serial timing, FIFOs, interrupts, and memory-mapped registers.
classdef peripheral_design < handle

    properties (Constant)
        % UART register offsets in bytes.
        DATA = 0;
        STATUS = 4;
        CONTROL = 8;
        BAUD = 12;
        FRAME = 16;
        IRQ_ENABLE = 20;
        IRQ_STATUS = 24;
        FIFO_LEVEL = 28;
        ERRORS = 32;

        % CONTROL bits for enabling the serial engines and internal loopback.
        TX_ENABLE = 1;
        RX_ENABLE = 2;
        LOOPBACK = 4;

        % STATUS flags for FIFO occupancy and serial activity.
        RX_READY = 1;
        TX_READY = 2;
        TX_EMPTY = 4;
        TX_BUSY = 8;
        RX_BUSY = 16;
        RX_FULL = 32;
        STATUS_ERROR = 64;
        TX_IDLE = 128;

        % Sticky error flags cleared by writing ones to ERRORS.
        PARITY_ERROR = 1;
        FRAMING_ERROR = 2;
        RX_OVERRUN = 4;
        TX_OVERFLOW = 8;

        % Interrupt causes reported by IRQ_STATUS and masked by IRQ_ENABLE.
        IRQ_RX_READY = 1;
        IRQ_TX_EMPTY = 2;
        IRQ_TX_IDLE = 4;
        IRQ_ERROR = 8;

        % DATA layout flags for a valid RX entry and its parity and framing errors.
        DATA_VALID = uint32(2147483648);
        DATA_PARITY_ERROR = uint32(512);
        DATA_FRAMING_ERROR = uint32(1024);

        % Receive states from start detection through stop-bit recovery.
        RX_IDLE = 0;
        RX_START = 1;
        RX_DATA = 2;
        RX_PARITY = 3;
        RX_STOP = 4;
        RX_WAIT_HIGH = 5;
        DATA_WIDTH = 32;
        ADDRESS_WIDTH = 32;
    end

    % Configuration, control registers, and observable serial state.
    properties (SetAccess = protected)
        config
        base_addr
        cycle = 0
        control = uint32(3)
        irq_enable = uint32(0)
        errors = uint32(0)
        tx = 1
        rx = 1
        rx_state = 0
    end

    % FIFO storage and in-flight serial timing state.
    properties (Access = protected)
        initial_config
        tx_fifo = uint32([])
        rx_fifo = uint32([])
        tx_frame = []
        tx_index = 1
        tx_phase = 0
        rx_phase = 0
        rx_data = uint32(0)
        rx_index = 0
        rx_stops = 0
        rx_parity_error = false
        rx_framing_error = false
    end

    % Status and sizing properties derived from the current UART state.
    properties (Dependent, SetAccess = private)
        tx_busy
        rx_busy
        tx_idle
        tx_level
        rx_level
        status
        irq_status
        irq
        data_mask
        frame_bits
    end

    methods
        % Validate the starting configuration and initialize UART state.
        function obj = peripheral_design(config, base_addr)
            if nargin < 1 || isempty(config)
                config = struct();
            end
            if nargin < 2
                base_addr = 0;
            end
            defaults = struct('clock_hz', 50000000, 'baud_rate', 115200, ...
                'data_bits', 8, 'parity', 'none', 'stop_bits', 1, ...
                'tx_fifo_depth', 16, 'rx_fifo_depth', 16);
            obj.config = obj.inputs(defaults, config);
            obj.config = obj.validate_config(obj.config);
            obj.initial_config = obj.config;
            validateattributes(base_addr, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'nonnegative', '<=', 4294967260});
            assert(mod(double(base_addr), 4) == 0, 'UART:Config', 'Base address must be word aligned');
            obj.base_addr = double(base_addr);
            obj.reset();
        end

        % Reset runtime state and registers while preserving the current frame format.
        function reset(obj)
            obj.cycle = 0;
            obj.control = uint32(3);
            obj.irq_enable = uint32(0);
            obj.errors = uint32(0);
            obj.tx_fifo = uint32([]);
            obj.rx_fifo = uint32([]);
            obj.rx = 1;
            obj.abort_tx();
            obj.abort_rx();
        end

        function v = get.tx_busy(obj)
            v = ~isempty(obj.tx_frame);
        end

        function v = get.rx_busy(obj)
            v = ~any(obj.rx_state == [obj.RX_IDLE obj.RX_WAIT_HIGH]);
        end

        function v = get.tx_idle(obj)
            v = ~obj.tx_busy && isempty(obj.tx_fifo);
        end

        function v = get.tx_level(obj)
            v = numel(obj.tx_fifo);
        end

        function v = get.rx_level(obj)
            v = numel(obj.rx_fifo);
        end

        % Select the payload bits that fit the configured data width.
        function v = get.data_mask(obj)
            v = uint32(2^obj.config.data_bits-1);
        end

        % Count start, data, optional parity, and stop bits.
        function v = get.frame_bits(obj)
            v = 1 + obj.config.data_bits + ~strcmp(obj.config.parity, 'none') + obj.config.stop_bits;
        end

        % Build STATUS from FIFO occupancy, serial activity, and sticky errors.
        function v = get.status(obj)
            v = uint32((obj.rx_level>0) + 2*(obj.tx_level<obj.config.tx_fifo_depth) + ...
                4*(obj.tx_level == 0) + 8*obj.tx_busy + 16*obj.rx_busy + ...
                32*(obj.rx_level == obj.config.rx_fifo_depth) + 64*(obj.errors ~= 0) + 128*obj.tx_idle);
        end

        % Report raw interrupt causes before applying IRQ_ENABLE.
        function v = get.irq_status(obj)
            v = uint32((obj.rx_level>0) + 2*(obj.tx_level == 0) + 4*obj.tx_idle + 8*(obj.errors ~= 0));
        end

        % Assert the interrupt output when any enabled cause is active.
        function v = get.irq(obj)
            v = bitand(obj.irq_status, obj.irq_enable) ~= 0;
        end

        % Queue a character and latch TX overflow if the FIFO is full.
        function ok = write_data(obj, data)
            validateattributes(data, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'nonnegative', '<=', double(obj.data_mask)});
            ok = obj.tx_level < obj.config.tx_fifo_depth;
            if ok
                obj.tx_fifo(end+1) = uint32(data);
            else
                obj.errors = bitor(obj.errors, uint32(obj.TX_OVERFLOW));
            end
        end

        % Pop the oldest available RX word with its parity and framing flags.
        function word = read_data(obj)
            % An empty RX FIFO returns an empty array.
            value = obj.read_reg(obj.DATA);
            if value == 0
                word = [];
                return;
            end
            word = struct('data', bitand(value, uint32(511)), ...
                'parity_error', bitand(value, obj.DATA_PARITY_ERROR) ~= 0, ...
                'framing_error', bitand(value, obj.DATA_FRAMING_ERROR) ~= 0);
        end

        % Apply a new baud rate or frame format while both engines and FIFOs are idle.
        function configure(obj, varargin)
            assert(obj.tx_idle && obj.rx_state == obj.RX_IDLE && obj.rx_level == 0, ...
                'UART:Busy', 'Configuration requires idle FSMs and empty FIFOs');
            c = obj.config;
            fmt = struct('baud_rate', c.baud_rate, 'data_bits', c.data_bits, 'parity', c.parity, 'stop_bits', c.stop_bits);
            fmt = obj.inputs(fmt, varargin{:});
            names = fieldnames(fmt);
            for k = 1:numel(names)
                c.(names{k}) = fmt.(names{k});
            end
            obj.config = obj.validate_config(c);
            obj.abort_tx();
            obj.abort_rx();
        end

        % Observe a register value without consuming an RX entry.
        function value = peek_reg(obj, address)
            c = obj.config;
            switch double(address)
                case obj.DATA
                    value = uint32(0);
                    if obj.rx_level
                        value = obj.rx_fifo(1);
                    end
                case obj.STATUS
                    value = obj.status;
                case obj.CONTROL
                    value = obj.control;
                case obj.BAUD
                    value = uint32(c.baud_rate);
                case obj.FRAME
                    code = find(strcmp(c.parity, {'none', 'even', 'odd'}))-1;
                    value = uint32(c.data_bits+16*code+64*(c.stop_bits-1));
                case obj.IRQ_ENABLE
                    value = obj.irq_enable;
                case obj.IRQ_STATUS
                    value = obj.irq_status;
                case obj.FIFO_LEVEL
                    value = uint32(obj.tx_level+65536*obj.rx_level);
                case obj.ERRORS
                    value = obj.errors;
                otherwise
                    error('UART:Decode', 'Unmapped register');
            end
        end

        % Read a register and consume one RX entry when DATA is read.
        function value = read_reg(obj, address)
            value = obj.peek_reg(address);
            if address == obj.DATA && obj.rx_level
                obj.rx_fifo(1) = [];
            end
        end

        % Apply DATA and CONTROL side effects, configuration checks, and write-one-to-clear errors.
        function write_reg(obj, address, value)
            validateattributes(value, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'nonnegative', '<=', 4294967295});
            value = uint32(value);
            switch double(address)
                case obj.DATA
                    obj.write_data(bitand(value, obj.data_mask));
                case obj.CONTROL
                    assert(value <= 7, 'UART:Access', 'Reserved CONTROL bits must be zero');
                    obj.control = value;
                    if ~bitget(value, 1)
                        obj.abort_tx();
                    end
                    if ~bitget(value, 2)
                        obj.abort_rx();
                    end
                case obj.BAUD
                    obj.configure('baud_rate', double(value));
                case obj.FRAME
                    code = double(bitand(bitshift(value, -4), uint32(3)));
                    assert(value <= 127 && code < 3, 'UART:Access', 'Invalid FRAME value');
                    p = {'none', 'even', 'odd'};
                    obj.configure('data_bits', double(bitand(value, uint32(15))), ...
                        'parity', p{code+1}, 'stop_bits', 1+double(bitget(value, 7)));
                case obj.IRQ_ENABLE
                    obj.irq_enable = bitand(value, uint32(15));
                case obj.ERRORS
                    obj.errors = bitand(obj.errors, bitcmp(bitand(value, uint32(15))));
                case {obj.STATUS, obj.IRQ_STATUS, obj.FIFO_LEVEL}
                    error('UART:Access', 'Read-only register');
                otherwise
                    error('UART:Decode', 'Unmapped register');
            end
        end

        % Sample the previous TX value in loopback, then advance RX and TX by one clock.
        function value = tick(obj, rx)
            if nargin < 2
                rx = 1;
            end
            assert(isscalar(rx) && any(rx == [0 1]), 'UART:Input', 'RX must be zero or one');
            if bitget(obj.control, 3)
                rx = obj.tx;
            end
            obj.rx = double(rx);
            obj.tick_rx();
            obj.tick_tx();
            obj.cycle = obj.cycle+1;
            value = obj.tx;
        end

        % Translate the bus byte address to an aligned register offset within the UART window.
        function r = decode(obj, address)
            a = double(address)-obj.base_addr;
            assert(isscalar(a) && isfinite(a) && a == floor(a) && a >= 0 && a < 36, ...
                'UART:Decode', 'Unmapped register address');
            r = 4*floor(a/4);
        end

        % Apply byte lane selection to a non-destructive register read.
        function value = peek_word(obj, address, lanes)
            if nargin < 3
                lanes = 15;
            end
            value = bitand(obj.peek_reg(obj.decode(address)), obj.byte_mask(lanes));
        end

        % Read the decoded register and return the selected byte lanes.
        function value = read_word(obj, address, lanes)
            if nargin < 3
                lanes = 15;
            end
            mask = obj.byte_mask(lanes);
            value = bitand(obj.read_reg(obj.decode(address)), mask);
        end

        % Update only enabled bytes, using direct masked writes for DATA and ERRORS.
        function write_word(obj, address, data, strobe)
            if nargin < 4
                strobe = 15;
            end
            r = obj.decode(address);
            mask = obj.byte_mask(strobe);
            validateattributes(data, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'nonnegative', '<=', 4294967295});
            if strobe == 0
                return;
            end
            data = bitand(uint32(data), mask);
            if r == obj.DATA
                % DATA is a FIFO port, not a read-modify-write register.
                if bitand(uint32(strobe), uint32(1+2*(obj.config.data_bits == 9))) ~= 0
                    obj.write_reg(r, data);
                end
            elseif r == obj.ERRORS
                obj.write_reg(r, data);
            elseif any(r == [obj.STATUS obj.IRQ_STATUS obj.FIFO_LEVEL])
                error('UART:Access', 'Read-only register');
            else
                obj.write_reg(r, bitor(bitand(obj.peek_reg(r), bitcmp(mask)), data));
            end
        end

        % Allow enough system clocks for the requested serial frames to finish.
        function n = transfer_cycles(obj, count)
            if nargin < 2
                count = 1;
            end
            n = ceil(count*(obj.frame_bits+1)*obj.config.clock_hz/obj.config.baud_rate)+4;
        end
    end

    methods (Access = protected)
        % Restore the initial configuration on a bus reset, then clear runtime state.
        function reset_core(obj)
            obj.config = obj.initial_config;
            obj.reset();
        end

        % Cancel the active TX frame and return the output line high.
        function abort_tx(obj)
            obj.tx = 1;
            obj.tx_frame = [];
            obj.tx_index = 1;
            obj.tx_phase = 0;
        end

        % Discard the partial RX frame and reset the receive state.
        function abort_rx(obj)
            obj.rx_state = obj.RX_IDLE;
            obj.rx_phase = 0;
            obj.rx_data = uint32(0);
            obj.rx_index = 0;
            obj.rx_stops = 0;
            obj.rx_parity_error = false;
            obj.rx_framing_error = false;
        end

        % Build a frame with a low start bit, LSB-first data, optional parity, and high stop bits.
        function start_tx(obj)
            d = obj.tx_fifo(1);
            obj.tx_fifo(1) = [];
            c = obj.config;
            bits = double(bitget(d, 1:c.data_bits));
            obj.tx_frame = [0 bits];
            if ~strcmp(c.parity, 'none')
                obj.tx_frame(end+1) = obj.parity_bit(d, c.parity);
            end
            obj.tx_frame = [obj.tx_frame ones(1, c.stop_bits)];
            obj.tx_index = 1;
            obj.tx = 0;
        end

        % Advance the transmitter at baud boundaries and retain fractional phase across queued frames.
        function tick_tx(obj)
            if ~bitget(obj.control, 1)
                return;
            end
            if ~obj.tx_busy
                if obj.tx_level
                    obj.tx_phase = 0;
                    obj.start_tx();
                end
                return;
            end
            % Retain fractional phase across consecutive frames.
            obj.tx_phase = obj.tx_phase+obj.config.baud_rate;
            if obj.tx_phase < obj.config.clock_hz
                return;
            end
            obj.tx_phase = obj.tx_phase-obj.config.clock_hz;
            obj.tx_index = obj.tx_index+1;
            if obj.tx_index <= numel(obj.tx_frame)
                obj.tx = obj.tx_frame(obj.tx_index);
            elseif obj.tx_level
                obj.start_tx();
            else
                obj.abort_tx();
            end
        end

        % Confirm the start after half a bit, then sample data, parity, and stop bits one bit apart.
        function tick_rx(obj)
            if ~bitget(obj.control, 2)
                return;
            end
            line = obj.rx;
            c = obj.config;
            if obj.rx_state == obj.RX_WAIT_HIGH
                if line
                    obj.rx_state = obj.RX_IDLE;
                end
                return;
            elseif obj.rx_state == obj.RX_IDLE
                if ~line
                    obj.abort_rx();
                    obj.rx_state = obj.RX_START;
                end
                return;
            end
            % Double the phase rate to represent half-bit sampling exactly.
            obj.rx_phase = obj.rx_phase+2*c.baud_rate;
            threshold = c.clock_hz*(1+(obj.rx_state ~= obj.RX_START));
            if obj.rx_phase < threshold
                return;
            end
            obj.rx_phase = obj.rx_phase-threshold;
            switch obj.rx_state
                case obj.RX_START
                    if line
                        obj.abort_rx();
                    else
                        obj.rx_state = obj.RX_DATA;
                    end
                case obj.RX_DATA
                    obj.rx_data = bitset(obj.rx_data, obj.rx_index+1, line);
                    obj.rx_index = obj.rx_index+1;
                    if obj.rx_index == c.data_bits
                        if strcmp(c.parity, 'none')
                            obj.rx_state = obj.RX_STOP;
                        else
                            obj.rx_state = obj.RX_PARITY;
                        end
                    end
                case obj.RX_PARITY
                    obj.rx_parity_error = line ~= obj.parity_bit(obj.rx_data, c.parity);
                    obj.rx_state = obj.RX_STOP;
                case obj.RX_STOP
                    obj.rx_framing_error = obj.rx_framing_error || ~line;
                    obj.rx_stops = obj.rx_stops+1;
                    if obj.rx_stops == c.stop_bits
                        obj.finish_rx(line);
                    end
            end
        end

        % Store the received word with error flags or latch an overrun if the FIFO is full.
        function finish_rx(obj, line)
            word = bitor(obj.DATA_VALID, obj.rx_data);
            if obj.rx_parity_error
                word = bitor(word, obj.DATA_PARITY_ERROR);
                obj.errors = bitor(obj.errors, uint32(obj.PARITY_ERROR));
            end
            if obj.rx_framing_error
                word = bitor(word, obj.DATA_FRAMING_ERROR);
                obj.errors = bitor(obj.errors, uint32(obj.FRAMING_ERROR));
            end
            if obj.rx_level == obj.config.rx_fifo_depth
                obj.errors = bitor(obj.errors, uint32(obj.RX_OVERRUN));
            else
                obj.rx_fifo(end+1) = word;
            end
            obj.abort_rx();
            if ~line
                obj.rx_state = obj.RX_WAIT_HIGH;
            end
        end
    end

    methods (Static)
        % Merge a structure or name/value pairs into the supported input fields.
        function s = inputs(s, varargin)
            if numel(varargin) == 1 && isstruct(varargin{1})
                t = varargin{1};
                assert(isscalar(t), 'UART:Input', 'Expected scalar structure');
                names = fieldnames(t);
                for k = 1:numel(names)
                    n = names{k};
                    assert(isfield(s, n), 'UART:Input', 'Unknown field: %s', n);
                    s.(n) = t.(n);
                end
            else
                assert(mod(numel(varargin), 2) == 0, 'UART:Input', 'Expected name/value pairs');
                for k = 1:2:numel(varargin)
                    n = char(varargin{k});
                    assert(isfield(s, n), 'UART:Input', 'Unknown field: %s', n);
                    s.(n) = varargin{k+1};
                end
            end
        end

        % Check timing, frame format, and FIFO depth limits.
        function c = validate_config(c)
            names = {'clock_hz', 'baud_rate', 'data_bits', 'stop_bits', 'tx_fifo_depth', 'rx_fifo_depth'};
            for k = 1:numel(names)
                n = names{k};
                validateattributes(c.(n), {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'positive'});
                c.(n) = double(c.(n));
            end
            c.parity = char(c.parity);
            assert(c.clock_hz >= 8*c.baud_rate && c.clock_hz <= 2^51 && c.baud_rate <= 4294967295 && ...
                any(c.data_bits == 5:9) && any(c.stop_bits == [1 2]) && ...
                any(strcmp(c.parity, {'none', 'even', 'odd'})) && ...
                c.tx_fifo_depth <= 65535 && c.rx_fifo_depth <= 65535, 'UART:Config', 'Invalid UART configuration');
        end

        % Compute the parity bit from the payload and the selected even or odd mode.
        function v = parity_bit(data, parity)
            v = mod(sum(double(bitget(uint32(data), 1:9)))+strcmp(parity, 'odd'), 2);
        end

        % Select the byte lanes for a naturally aligned byte, halfword, or word transfer.
        function s = lanes(address, size_code)
            a = double(address);
            n = double(size_code);
            assert(isscalar(a) && isfinite(a) && a >= 0 && a <= 4294967295 && a == floor(a) && ...
                isscalar(n) && any(n == [0 1 2]) && mod(a, 2^n) == 0, 'UART:Access', 'Unsupported size or alignment');
            s = uint32((2^(2^n)-1)*2^mod(a, 4));
        end

        % Expand each enabled lane into eight mask bits.
        function mask = byte_mask(strobe)
            validateattributes(strobe, {'numeric', 'logical'}, {'scalar', 'real', 'finite', 'integer', 'nonnegative', '<=', 15});
            mask = uint32(0);
            for k = 0:3
                if bitget(uint32(strobe), k+1)
                    mask = bitor(mask, bitshift(uint32(255), 8*k));
                end
            end
        end

        % Recognize address, access, and validation failures for bus error responses.
        function yes = is_bus_error(exc)
            yes = strncmp(exc.identifier, 'UART:', 5) || strncmp(exc.identifier, 'MATLAB:expected', 15) || ...
                strncmp(exc.identifier, 'MATLAB:validators:', 18) || strncmp(exc.identifier, 'Octave:invalid-input-arg', 24);
        end

        % Validate a nonnegative number of bus wait clocks.
        function n = wait_count(n)
            validateattributes(n, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'nonnegative'});
            n = double(n);
        end

        % Verify bus writes, serial loopback, RX FIFO reads, and interrupt clearing.
        function bus_loopback_check(bus, write, read)
            write(8, 7);
            write(20, 1);
            payload = [85 165 0 255];
            for d = payload
                write(0, d);
            end
            for k = 1:bus.transfer_cycles(4)
                bus.tick();
            end
            assert(bus.irq && bitshift(read(28), -16) == 4);
            for d = payload
                assert(read(0) == bitor(bus.DATA_VALID, uint32(d)));
            end
            assert(~bus.irq && read(0) == 0 && read(32) == 0);
        end

        % Exercise all 30 frame formats, sticky errors, and recovery after a low stop bit.
        function self_test()
            for bits = 5:9
                for parity = {'none', 'even', 'odd'}
                    for stops = 1:2
                        u = peripheral_design(struct('clock_hz', 1000000, 'baud_rate', 115200, ...
                            'data_bits', bits, 'parity', parity{1}, 'stop_bits', stops));
                        u.write_reg(u.CONTROL, 7);
                        d = [0 double(u.data_mask) 21];
                        for x = d
                            assert(u.write_data(x));
                        end
                        for k = 1:u.transfer_cycles(numel(d))
                            u.tick();
                        end
                        for x = d
                            w = u.read_data();
                            assert(w.data == x && ~w.parity_error && ~w.framing_error);
                        end
                        assert(u.errors == 0 && u.tx_idle && u.rx_level == 0);
                    end
                end
            end
            u = peripheral_design(struct('clock_hz', 1000000, 'baud_rate', 100000, 'tx_fifo_depth', 1, 'rx_fifo_depth', 1));
            u.write_reg(u.CONTROL, 7);
            u.write_reg(u.IRQ_ENABLE, 8);
            assert(u.write_data(1));
            assert(~u.write_data(2));
            assert(u.irq);
            u.write_word(32, 8, 1);
            assert(~u.irq);
            for k = 1:u.transfer_cycles()
                u.tick();
            end
            assert(u.read_reg(0) == bitor(u.DATA_VALID, uint32(1)));
            % Inject a frame with incorrect even parity and a low stop bit.
            u.configure('parity', 'even');
            u.write_reg(u.CONTROL, 3);
            bits = [0 zeros(1, 8) 1 0];
            for b = bits
                for k = 1:10
                    u.tick(b);
                end
            end
            assert(u.errors == 3 && u.rx_state == u.RX_WAIT_HIGH);
            for k = 1:120
                u.tick(0);
            end
            assert(u.rx_level == 1);
            u.tick(1);
            assert(u.rx_state == u.RX_IDLE);
            fprintf('peripheral_design: 30 frame formats and error checks passed.\n');
        end

        % Run a UTF-8 loopback demonstration and record serial line transitions.
        function [received, trace] = demo(message, config)
            if nargin < 1
                message = 'UART test';
            end
            if nargin < 2
                config = struct();
            end
            u = peripheral_design(config);
            u.write_reg(u.CONTROL, 7);
            pending = double(unicode2native(char(message), 'UTF-8'));
            received = uint8([]);
            trace = [0 1 1 0];
            for k = 1:u.transfer_cycles(numel(pending))
                while ~isempty(pending) && u.tx_level<u.config.tx_fifo_depth
                    u.write_data(pending(1));
                    pending(1) = [];
                end
                u.tick();
                row = [u.cycle u.tx u.rx u.rx_state];
                if any(row(2:4) ~= trace(end, 2:4))
                    trace(end+1, :) = row;
                end %#ok<AGROW>
                if u.rx_level
                    w = u.read_data();
                    received(end+1) = uint8(w.data);
                end %#ok<AGROW>
                if isempty(pending) && u.tx_idle && ~u.rx_level
                    break;
                end
            end
            assert(u.errors == 0 && isequal(received, uint8(unicode2native(char(message), 'UTF-8'))), 'UART:Demo', 'Loopback failed');
        end
    end
end
