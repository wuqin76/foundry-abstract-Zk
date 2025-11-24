// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {
    IAccount,
    ACCOUNT_VALIDATION_SUCCESS_MAGIC
} from "lib/era-contracts/lib/@matterlabs/zksync-contracts/l2/system-contracts/interfaces/IAccount.sol";
import {
    TransactionHelper,
    Transaction
} from "lib/era-contracts/lib/@matterlabs/zksync-contracts/l2/system-contracts/libraries/TransactionHelper.sol";
import {Utils} from "lib/era-contracts/lib/@matterlabs/zksync-contracts/l2/system-contracts/libraries/Utils.sol";
import {
    SystemContractsCaller
} from "lib/era-contracts/lib/@matterlabs/zksync-contracts/l2/system-contracts/libraries/SystemContractsCaller.sol";
import {
    NONCE_HOLDER_SYSTEM_CONTRACT,
    BOOTLOADER_FORMAL_ADDRESS,
    DEPLOYER_SYSTEM_CONTRACT
} from "lib/era-contracts/system-contracts/contracts/Constants.sol";
import {
    INonceHolder
} from "lib/era-contracts/lib/@matterlabs/zksync-contracts/l2/system-contracts/interfaces/INonceHolder.sol";
import {MessageHashUtils} from "lib/openzeppelin-contracts/contracts/utils/cryptography/MessageHashUtils.sol";
import {ECDSA} from "lib/openzeppelin-contracts/contracts/utils/cryptography/ECDSA.sol";
import {Ownable} from "lib/openzeppelin-contracts/contracts/access/Ownable.sol";

contract ZkMinimalAccount is IAccount, Ownable {
    using TransactionHelper for Transaction;
    using ECDSA for bytes32;

    error ZKMinimalAccount__NotEnoughBalance();
    error ZKMinimalAccount__NotFromBootLoader();
    error ZkMinimalAccount__ExecutionFailed();
    error ZKMinimalAccount__NotFromBootLoaderOrOwner();
    error ZKMinimalAccount__FailedToPay();

    modifier requireFromBootLoader() {
        if (msg.sender != BOOTLOADER_FORMAL_ADDRESS) {
            revert ZKMinimalAccount__NotFromBootLoader();
        }
        _;
    }

    modifier requireFromBootLoaderOrOwner() {
        if (msg.sender != BOOTLOADER_FORMAL_ADDRESS && msg.sender != owner()) {
            revert ZKMinimalAccount__NotFromBootLoaderOrOwner();
        }
        _;
    }

    constructor() Ownable(msg.sender) {}

    receive() external payable {}

    function validateTransaction(
        bytes32,
        /*_txHash*/
        bytes32,
        /*_suggestedSignedHash*/
        Transaction calldata _transaction
    )
        external
        payable
        requireFromBootLoader
        returns (bytes4 magic)
    {
        return _validateTransaction(_transaction);
    }

    function executeTransaction(
        bytes32,
        /*_txHash*/
        bytes32,
        /*_suggestedSignedHash */
        Transaction calldata _transaction
    )
        external
        payable
        requireFromBootLoaderOrOwner
    {
        return _executeTransaction(_transaction);
    }

    // There is no point in providing possible signed hash in the `executeTransactionFromOutside` method,
    // since it typically should not be trusted.
    function executeTransactionFromOutside(Transaction calldata _transaction) external payable {
        _validateTransaction(_transaction);
        _executeTransaction(_transaction);
    }

    function payForTransaction(
        bytes32,
        /*_txHash*/
        bytes32,
        /*_suggestedSignedHash*/
        Transaction calldata _transaction
    )
        external
        payable
    {
        bool success = _transaction.payToTheBootloader();
        if (!success) {
            revert ZKMinimalAccount__FailedToPay();
        }
    }

    function prepareForPaymaster(
        bytes32,
        /*_txHash*/
        bytes32,
        /*_possibleSignedHash*/
        Transaction calldata _transaction
    )
        external
        payable {}

    function _validateTransaction(Transaction calldata _transaction) internal returns (bytes4 magic) {
        // Call nonceholder
        // increment nonce
        // call(x, y, z) -> system contract call
        SystemContractsCaller.systemCallWithPropagatedRevert( //将操作封装成系统调用
            uint32(gasleft()),
            address(NONCE_HOLDER_SYSTEM_CONTRACT),
            0,
            abi.encodeCall(INonceHolder.incrementMinNonceIfEquals, (_transaction.nonce))
        );

        // Check for fee to pay
        uint256 totalRequiredBalance = _transaction.totalRequiredBalance();
        if (totalRequiredBalance > address(this).balance) {
            revert ZKMinimalAccount__NotEnoughBalance();
        }

        // Check the signature
        bytes32 txHash = _transaction.encodeHash();
        // bytes32 convertedHash = MessageHashUtils.toEthSignedMessageHash(txHash);
        address signer = ECDSA.recover(txHash, _transaction.signature);
        bool isValidSigner = signer == owner();
        if (isValidSigner) {
            magic = ACCOUNT_VALIDATION_SUCCESS_MAGIC;
        } else {
            magic = bytes4(0);
        }
        return magic;
    }

    function _executeTransaction(Transaction calldata _transaction) internal {
        // 解析交易参数
        address to = address(uint160(_transaction.to));
        uint128 value = Utils.safeCastToU128(_transaction.value);
        bytes memory data = _transaction.data;

        // ═══════════════════════════════════════════════════════════════════════
        // 判断调用类型：系统调用 vs 普通调用
        // ═══════════════════════════════════════════════════════════════════════

        if (to == address(DEPLOYER_SYSTEM_CONTRACT)) {
            // 🔹 场景：部署新合约
            //
            // 为什么需要系统调用？
            //   ✅ DEPLOY_SYSTEM_CONTRACT 是系统合约
            //   ✅ 部署合约需要特权（修改合约存储、分配地址等）
            //   ✅ 必须使用 isSystem=true 才能调用
            //
            // 这里 systemCallWithPropagatedRevert 的作用：
            //   1. 设置 isSystem=true 获得特权
            //   2. 调用 DEPLOY_SYSTEM_CONTRACT
            //   3. 如果部署失败，revert 错误信息
            //
            // 注意：这里的 data 已经是编码好的 calldata
            //       不需要 abi.encodeCall，因为来自用户输入

            uint32 gas = Utils.safeCastToU32(gasleft());
            SystemContractsCaller.systemCallWithPropagatedRevert(gas, to, value, data);
        } else {
            // 🔹 场景：调用普通合约（转账、调用 DApp 等）
            //
            // 为什么用普通调用？
            //   ✅ 普通合约不需要特权
            //   ✅ isSystem=false 足够了
            //   ✅ 更安全（避免滥用特权）

            bool success;
            assembly {
                // 使用低级 call 指令
                success := call(gas(), to, value, add(data, 0x20), mload(data), 0, 0)
            }
            if (!success) {
                revert ZkMinimalAccount__ExecutionFailed();
            }
        }
    }
}
//FOUNDRY_PROFILE=zksync forge build --zksync
