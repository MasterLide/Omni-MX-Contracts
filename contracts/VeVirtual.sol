// SPDX-License-Identifier: MIT
pragma solidity >=0.8.20;

import "@openzeppelin/contracts-upgradeable/token/ERC20/ERC20Upgradeable.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Checkpoints} from "@openzeppelin/contracts/utils/structs/Checkpoints.sol";
import "@openzeppelin/contracts-upgradeable/token/ERC20/extensions/ERC20VotesUpgradeable.sol";
import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

library AddressCheckpoints {
    error CheckpointUnorderedInsertion();

    struct Trace {
        Checkpoint[] _checkpoints;
    }

    struct Checkpoint {
        uint48 _key;
        address _value;
    }

    function push(Trace storage self, uint48 key, address value) internal {
        return _insert(self._checkpoints, key, value);
    }

    function _insert(
        Checkpoint[] storage self,
        uint48 key,
        address value
    ) private {
        uint256 pos = self.length;

        if (pos > 0) {
            Checkpoint memory last = self[pos - 1];

            if (last._key > key) {
                revert CheckpointUnorderedInsertion();
            }

            if (last._key == key) {
                self[pos - 1]._value = value;
            } else {
                self.push(Checkpoint({_key: key, _value: value}));
            }
        } else {
            self.push(Checkpoint({_key: key, _value: value}));
        }
    }

    function latest(Trace storage self) internal view returns (address) {
        uint256 pos = self._checkpoints.length;
        return pos == 0 ? address(0) : self._checkpoints[pos - 1]._value;
    }

    function upperLookupRecent(
        Trace storage self,
        uint48 key
    ) internal view returns (address) {
        uint256 len = self._checkpoints.length;

        uint256 low = 0;
        uint256 high = len;

        if (len > 5) {
            uint256 mid = len - Math.sqrt(len);
            if (key < self._checkpoints[mid]._key) {
                high = mid;
            } else {
                low = mid + 1;
            }
        }

        uint256 pos = _upperBinaryLookup(self._checkpoints, key, low, high);

        return pos == 0 ? address(0) : self._checkpoints[pos - 1]._value;
    }

    function _upperBinaryLookup(
        Checkpoint[] storage self,
        uint48 key,
        uint256 low,
        uint256 high
    ) private view returns (uint256) {
        while (low < high) {
            uint256 mid = Math.average(low, high);
            if (self[mid]._key > key) {
                high = mid;
            } else {
                low = mid + 1;
            }
        }
        return high;
    }
}
interface IMiner {
    function newStake(address _user, uint256 _stakeAmount) external;

    function removeStake(address _user, uint256 _stakeAmount)external;
}

interface IVeVirtualToken {
    function initialize(
        string memory _name,
        string memory _symbol,
        address _owner,
        address _assetToken,
        uint256 _matureAt,
        bool _canStake
    ) external;

    function stake(
        uint256 amount,
        address receiver,
        address delegatee
    ) external;

    function withdraw(uint256 amount) external;

    function getPastDelegates(
        address account,
        uint256 timepoint
    ) external view returns (address);

    function getPastBalanceOf(
        address account,
        uint256 timepoint
    ) external view returns (uint256);
}

contract VeVirtualToken is IVeVirtualToken, ERC20Upgradeable, ERC20VotesUpgradeable, Ownable {
    using SafeERC20 for IERC20;
    using Checkpoints for Checkpoints.Trace208;
    using AddressCheckpoints for AddressCheckpoints.Trace;

    address public mineaddr;
    address public assetToken; // This is the token that is staked
    uint256 public matureAt; // The timestamp when the founder can withdraw the tokens
    bool public canStake; // To control private/public agent mode    
    mapping(address => AddressCheckpoints.Trace) private _delegateeCheckpoints;

    constructor()Ownable(address(0xdead)) {
        //_disableInitializers();
    }

    function initialize(   
        string memory _name,
        string memory _symbol,
        address _owner,
        address _assetToken,
        uint256 _matureAt,
        bool _canStake) external initializer {
        __ERC20_init(_name, _symbol);
        __ERC20Votes_init();
        _transferOwnership(_owner);

        matureAt = _matureAt;
        assetToken = _assetToken;
        canStake = _canStake;
    }

    mapping(address => Checkpoints.Trace208) private _balanceCheckpoints;

    bool internal locked;

    modifier noReentrant() {
        require(!locked, "cannot reenter");
        locked = true;
        _;
        locked = false;
    }

    function _delegate(address account, address delegatee) internal override {
        super._delegate(account, delegatee);
        _delegateeCheckpoints[account].push(clock(), delegatee);
    }

    function _getPastDelegates(
        address account,
        uint256 timepoint
    ) internal view virtual returns (address) {
        uint48 currentTimepoint = clock();
        if (timepoint >= currentTimepoint) {
            revert ERC5805FutureLookup(timepoint, currentTimepoint);
        }
        return
            _delegateeCheckpoints[account].upperLookupRecent(
                SafeCast.toUint48(timepoint)
            );
    }

    // Stakers have to stake their tokens and delegate to a validator
    function stake(uint256 amount, address receiver, address delegatee) public {
        require(
            canStake || totalSupply() == 0,
            "Staking is disabled for private"
        ); // Either public or first staker

        address sender = _msgSender();
        require(amount > 0, "Cannot stake 0");
        require(
            IERC20(assetToken).balanceOf(sender) >= amount,
            "Insufficient asset token balance"
        );
        require(
            IERC20(assetToken).allowance(sender, address(this)) >= amount,
            "Insufficient asset token allowance"
        );

        IERC20(assetToken).safeTransferFrom(sender, address(this), amount);
        _mint(receiver, amount);
        _delegate(receiver, delegatee);
        _balanceCheckpoints[receiver].push(
            clock(),
            SafeCast.toUint208(balanceOf(receiver))
        );

        if(mineaddr != address(0)) IMiner(mineaddr).newStake(receiver, amount);
    }

    function setCanStake(bool _canStake) public onlyOwner{
        canStake = _canStake;
    }

    function setMatureAt(uint256 _matureAt) public onlyOwner{
        matureAt = _matureAt;
    }

    function setMiner(address _miner) public onlyOwner{
        mineaddr = _miner;
    }

    function withdraw(uint256 amount) public noReentrant {
        address sender = _msgSender();
        require(balanceOf(sender) >= amount, "Insufficient balance");
        require(block.timestamp >= matureAt, "Not mature yet");

        _burn(sender, amount);
        _balanceCheckpoints[sender].push(
            clock(),
            SafeCast.toUint208(balanceOf(sender))
        );

        IERC20(assetToken).safeTransfer(sender, amount);

        if(mineaddr != address(0)) IMiner(mineaddr).removeStake(sender, amount);
    }

    function getPastBalanceOf(
        address account,
        uint256 timepoint
    ) public view returns (uint256) {
        uint48 currentTimepoint = clock();
        if (timepoint >= currentTimepoint) {
            revert ERC5805FutureLookup(timepoint, currentTimepoint);
        }
        return
            _balanceCheckpoints[account].upperLookupRecent(
                SafeCast.toUint48(timepoint)
            );
    }

    // This is non-transferable token
    function transfer(
        address /*to*/,
        uint256 /*value*/
    ) public override returns (bool) {
        revert("Transfer not supported");
    }

    function transferFrom(
        address /*from*/,
        address /*to*/,
        uint256 /*value*/
    ) public override returns (bool) {
        revert("Transfer not supported");
    }

    function approve(
        address /*spender*/,
        uint256 /*value*/
    ) public override returns (bool) {
        revert("Approve not supported");
    }

    // The following functions are overrides required by Solidity.
    function _update(
        address from,
        address to,
        uint256 value
    ) internal override(ERC20Upgradeable, ERC20VotesUpgradeable) {
        super._update(from, to, value);
    }

    function getPastDelegates(
        address account,
        uint256 timepoint
    ) public view returns (address) {
        return _getPastDelegates(account, timepoint);
    }

    function _msgSender() internal view override(Context,ContextUpgradeable) returns (address) {
        return msg.sender;
    }

    function _msgData() internal view override(Context,ContextUpgradeable) returns (bytes calldata) {
        return msg.data;
    }

    function _contextSuffixLength() internal view override(Context,ContextUpgradeable) returns (uint256) {
        return 0;
    }
}
